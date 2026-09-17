{
  "summary": "调研珠光/哑光/玛瑙/彩云气球的真实观感与可用的着色器做法",
  "agentCount": 8,
  "logs": [
    "调研完成：7/7 条线程返回，共 93 条发现"
  ],
  "result": {
    "spec": "# BalloonSpace 六材质着色器实现规格\n\n面向马上要改 shader 的工程师。所有数值都是可直接填进 uniform 的起始值，标注「起始值」的都允许调，标注「硬约束」的改了会失真。\n\n---\n\n## 0. 总原则：两个正交轴，不是六套 shader\n\n调研里最重要的一条结论：中文市场那四个词不在同一个维度上。\n\n- 珠光、哑光、金属、水晶是**表面处理**（finish，工厂配方 + 表面粗糙度）\n- 玛瑙、彩云是**花纹**（pattern，浸胶时多色乳胶混流，改的是球皮里的体色分布）\n\n英文厂商的 finish 分类表里根本没有 agate 这一档，Qualatex 把 SuperAgate 单列为印花产品线。工艺上两者是不同工序，所以市面上真的存在「哑光玛瑙」「珠光玛瑙」。\n\n**实现上因此拆成两层：**\n\n```\nalbedo(uv, λ)   ← 体色场：纯色 / 玛瑙(2色) / 彩云(4色)\nsurface(n, h)   ← 表面项：高光双瓣 + rim + 漫反射模型 + 可选干涉色\n```\n\n六个「材质」是这两层的组合，不是六个分支。建议用 Metal 的 `[[function_constant]]` 对每种材质特化编译一个 variant（纹理和 Oren-Nayar 的成本差 10 倍以上，不该让水晶球去跑空的 fbm 分支）。如果先不做特化，退而求其次用 `extra.y = materialKind` 做一次 uniform 分支，同一 draw call 内不会发散。\n\n### 贯穿全部六种的两条物理耦合（不要漏）\n\n**（A）λ 减薄。** 橡胶拉伸时体积近似守恒，面内拉 λ 倍则壁厚按 1/λ 掉。颜料是体吸收（Beer-Lambert），壁薄则色浅、透射高。行业原话是充气后壁被拉薄到 the balloon becomes translucent，且「欠充的球颜色明显更暗，充满才是真色」。所以每种材质的 alpha 都要挂到 λ 上，只是系数不同（`kThin`）。这是一条几乎白送的真实感来源，你们已经有 λ 了。\n\n**（B）纹路在材料坐标系。** 玛瑙的色素是和乳胶一起硫化进球皮的，不是贴在表面。所以纹路必须用 `in.uv`（material-space）采样，随顶点位移被动拉伸，绝不能用屏幕空间噪声。同理，纹路的对比度要随 λ 下降（吹到极限的玛瑙球会变成淡色宽带）。\n\n---\n\n## 1. Uniforms 扩展\n\n现有四个分量确实占满了，但**不透明度这一档不需要新字段**：`material.xyzw` 的语义已经够表达六种材质的不透明度差异，每种材质只是填一组不同的值。真正要新增的是表面项和纹理参数。\n\n现有：\n\n| 字段 | 分量 | 含义 |\n|---|---|---|\n| `material` | x | 基础不透明度倍率 |\n| | y | 轮廓处不透明度倍率 |\n| | z | 中心处不透明度倍率 |\n| | w | 用户透明度只作用于中心的系数 |\n| `extra` | x | 镜面高光增益（现有） |\n\n新增（追加到 Uniforms 尾部，Swift 侧全部用 `SIMD4<Float>`，16 字节自然对齐，不会破坏现有偏移）：\n\n| 字段 | 分量 | 含义 | 谁用 |\n|---|---|---|---|\n| `extra` | **y** | `materialKind`：0水晶 1珠光 2哑光 3金属 4玛瑙 5彩云 | 全部 |\n| `surfaceA` | x | 窄瓣指数 `specExpN` | 全部 |\n| | y | 窄瓣增益 `specGainN` | 全部 |\n| | z | 宽瓣指数 `specExpW` | 全部 |\n| | w | 宽瓣增益 `specGainW` | 全部 |\n| `surfaceB` | x | rim 指数 `rimPow` | 全部 |\n| | y | rim 增益 `rimGain` | 全部 |\n| | z | Oren-Nayar 粗糙度 `sigma` | 哑光 |\n| | w | λ 减薄指数 `kThin` | 全部 |\n| `surfaceC` | x | 薄膜厚度 `filmNM`（纳米） | 珠光 |\n| | y | 干涉/染色增益 `iridGain` | 珠光、金属 |\n| | z | 伪环境反射率 `envReflect` | 金属 |\n| | w | 底色掺白量 `chalk` | 哑光、珠光 |\n| `patternA` | xy | 条带频率向量 `bandFreq` | 玛瑙、彩云 |\n| | z | 噪声频率 `noiseFreq` | 玛瑙、彩云 |\n| | w | 域扭曲强度 `warp` | 玛瑙、彩云 |\n| `patternB` | xy | 逐球随机种子 `seed` | 玛瑙、彩云 |\n| | z | 条带锐度 `sharp` | 玛瑙、彩云 |\n| | w | 纹路随λ淡出系数 `patFade` | 玛瑙、彩云 |\n| `tint0` | rgb | 花纹色1（玛瑙用 rgb 作为主色，a 未用） | 玛瑙、彩云 |\n| `tint1` | rgb | 花纹色2 | 彩云 |\n| `tint2` | rgb | 花纹色3 | 彩云 |\n\n`tint0/1/2` 三个 float4 只有彩云全用，玛瑙只用 `tint0`。如果你们介意常量缓冲大小，可以把三个 tint 压成一个 `float4 palette` 走 IQ 余弦调色板（见第 8 节方案 A），但我不推荐，理由在第 8 节。\n\n---\n\n## 2. 水晶（基准，不改）\n\n**1）观感目标**：半透明乳胶，光能穿过去、隐约看得见后面的轮廓，但永远不是玻璃（Latex is made from rubber and can never be 100% clear，乳胶本身带雾度）。\n\n**2）不透明度**：基准。`material = (1.00, 1.00, 1.00, 1.00)`（即现状）。轮廓不透明度高于中心是对的，符合掠射方向光程长的物理。\n\n**3）高光**：维持现状。\n\n- `surfaceA = (40.0, 0.62, 8.0, 0.13)`\n- `surfaceB = (3.0, 0.18, 0.0, 0.28)` ← `kThin` 给 0.28，水晶对拉伸最敏感\n- 无色偏。rim 窄而亮，可以微微带一点底色（`rimTint = mix(white, base, 0.25)`）。\n\n**4）纹理**：不需要。\n\n**5）Uniforms**：只填 `surfaceA`、`surfaceB`，`extra.y = 0`。\n\n**唯一建议的改动**：现在如果没有那层「雾」，就已经偏离真实乳胶了。可以在中心区加一个极低的常数散射底：`rgb += base * 0.04 * centerness`。这是一行，值得加。\n\n---\n\n## 3. 珠光\n\n**1）观感目标**：不透明的标准色球罩了一层更亮的绸缎柔光，本体色比同色普通球偏淡偏奶白，高光是宽而糊、边缘化开的一大片光带，绝不是一个锐利白核，掠射处有极弱的暖向色偏。\n\n依据：中文侧唯一反复被转载的描述是「珠光球反光度比普通球强、看起来会比普通球亮一些」「普通球在色彩上比珠光球鲜艳」；国际分类明确 Pearl 系 are opaque like the Fashion colors，与 Jewel/Crystal 互斥；成因是云母片（crushed mica）镀 TiO₂，粒子平行于表面排列产生多重反射折射，能量在角度上被摊开，所以是柔光不是镜面点。\n\n**2）不透明度（相对水晶）**：**必须关掉中心透光**。这是珠光与水晶最硬的一条分界，珠光球背面的轮廓不应该透出来。\n\n- `material = (1.55, 1.00, 1.85, 0.35)`\n- 关键是把 z（中心）抬到超过 y（轮廓），抹平「中心更透」这个水晶特征；w 压到 0.35，让用户拉透明度时珠光球不会一下变回水晶。\n- `kThin = 0.12`（珠光不透，对拉伸减薄不敏感）\n\n**3）高光**：\n\n- `surfaceA = (30.0, 0.42, 5.0, 0.26)`。相对水晶：**窄瓣指数和增益一起降，宽瓣指数降、增益升**。宽瓣是主角，负责那条绸缎光带。\n- rim：`surfaceB.xy = (2.2, 0.30)`。比水晶更宽更亮一点，模拟「整球一层底噪式泛光」。\n- **有色偏，但必须很弱**。`iridGain = 0.10`（允许范围 0.06~0.15）。行业里「真正的虹彩（iridescent）」被明确归给铝箔球，乳胶球做强彩虹会立刻不像乳胶。\n- 色偏用薄膜干涉算（珠光颜料本身就是薄膜干涉，和肥皂泡同一个物理，只是被稀释和随机取向了），**加在 spec 上，不要乘进 albedo**，并用 Fresnel 遮罩使它只在轮廓显现。\n- 底色处理：`albedo = mix(desaturate(base, 0.85), white, chalk)`，`chalk = 0.08`。这对应「珠光粉遮盖力弱、稀释了纯色」。\n\n**4）纹理**：不需要。珠光气球没有纹路，是均匀的，工艺上没有产生宏观不均匀的机制。**不要给珠光接任何 noise/veining**。如果一定要加细节，只能是各向同性、低对比、尺度远小于高光带的微闪，但派对球用的是细粒径珠光粉（丝绢光泽档），我建议直接不做。\n\n**5）Uniforms**：`extra.y = 1`，`extra.z` 未用（`iridGain` 走 `surfaceC.y`），`surfaceC = (380.0, 0.10, 0.0, 0.08)`。\n\n薄膜厚度 `filmNM` 起始值 380，并且**要除以 λ**：橡胶拉伸变薄则 OPD 变小、色相蓝移，这样「用力吹大的气球边缘泛青」是免费出现的。\n\n---\n\n## 4. 哑光\n\n**1）观感目标**：磨砂玻璃般的雾面，没有刺眼反光点但有一层天鹅绒微光（velvet sheen），颜色像蒙了一层粉（chalky、muted），明暗梯度被压平。\n\n依据：厂商原话 a frosted finish with no noticeable glare、soft chalky finish、muted and velvety；Sempertex Pastel Matte 规格直接标 Opaque (Not see through)。\n\n**2）不透明度**：**六种里最不透明的一档之一，而且要最均匀**。\n\n- `material = (1.75, 0.95, 2.10, 0.15)`\n- 注意 y 要压到 0.95（略低于基础），z 抬到 2.10：目标是让轮廓和中心的不透明度**几乎没有差别**。哑光球是纯反射体，不该有任何「边缘更实、中心更透」的读数。\n- `kThin = 0.08`\n\n**3）高光**：这是最容易做错的一档，有两个坑。\n\n**坑一：只降指数不降增益。** 粗糙度增加的物理后果被准确描述为 wider and dimmer，高光瓣同时变宽**和**变暗。只降指数会得到一坨发灰的大亮斑，看起来像塑料。\n\n- `surfaceA = (8.0, 0.07, 2.5, 0.05)`。相对水晶：指数除以 5，增益除以 8。两瓣都保留，宽瓣负责「有一点点油光」，去掉会变成纸。\n\n**坑二：把 rim 删掉。** Fresnel 在掠射角反射率升高是所有电介质共有的，和粗糙度无关；粗糙面只是把它散射开，能量还在、峰值被摊平（the edges-are-brighter Fresnel effect diminishes somewhat with rougher surfaces）。哑光是「宽而暗的一片雾」，不是「没有轮廓光」。\n\n- `surfaceB.xy = (1.8, 0.06)`。更好的做法是用 `boundaryDistance` 直接把 rim 摊成一条宽带而不是一根细线：\n  ```metal\n  float rimBand = 1.0 - smoothstep(0.0, 0.28, in.boundaryDistance);\n  rim = rimBand * rimGain;\n  ```\n- 无色偏。\n\n**漫反射换成 Oren-Nayar**，`sigma = 0.6`。这不是锦上添花：Lambert 的问题是边缘按 cos 掉到零、明暗梯度太陡；Oren-Nayar 的效果是边缘变暗减弱、整体对比降低、掠射回散射有峰，正好就是「看起来更平、像磨砂」的那种观感。在 2D 正交下 V=(0,0,1)，整个式子塌成几条 mad，几乎零成本。\n\n**底色泛白**：`chalk = 0.14`，并降饱和到 0.8。哑光不是「把高光调低」，物理上是往球皮里掺入散射粉体，结果是基色被粉体抬亮抬灰。这一步不做，出来的东西会像「暗的塑料」而不是「哑光乳胶」。\n\n**4）纹理**：不需要。消光剂是微米级粉体，尺度远小于肉眼可分辨，人眼读到的是一层雾而不是可数的颗粒。**加可见的颗粒噪点会立刻变成「脏」而不是「哑光」**。\n\n**5）Uniforms**：`extra.y = 2`，`surfaceB = (1.8, 0.06, 0.6, 0.08)`，`surfaceC.w = 0.14`。\n\n**顺带一条免费的真实感**（可选，推荐做）：真实乳胶球充气后几小时内会自己氧化起雾变哑光（lose their shine, and instead gain a velvet sheen），高温和阳光加速。所以哑光在真实球上不只是出厂材质，还是时间函数。你们可以让「哑光度」随充气时长缓慢上升，作用在 `sigma`、`chalk` 和 `specGain` 上。这比四个静态档位更贴近「真实乳胶贴在桌面上」这个目标。\n\n---\n\n## 5. 金属（铬金属色）\n\n**1）观感目标**：完全不透明、镜面级反光，颜色靠金属本身而不是底色，高光紧凑锐利，能照出周围的色块。\n\n依据：中文书里三档并列且用透明度区分，金属色「带有金属质感，但会有些许透明」，铬金属色「更强的金属质感，且完全不透明」；Qualatex Chrome 官方是 reflective surfaces / opaque, not see-through。光学上金属走单质铝片的一次性全波段镜面反射（能量集中、无波长选择性），与珠光的干涉是两回事。\n\n**⚠️ 这一档在 2D 无环境贴图下做不好，详见第 10 节。以下参数是「在约束下能做到的最好」，不是真金属。**\n\n**2）不透明度**：最实的一档。\n\n- `material = (1.80, 0.95, 2.15, 0.10)`\n- `kThin = 0.05`。注意有一条反直觉的动态特征：金属球未充气时铝片密集且平行于表面，反射最强；充气拉伸后铝片被稀释、取向打乱，**镜面反射会减弱**。所以 `specGainN` 应该随 λ 单调下降：`gainN *= mix(1.0, 0.65, saturate((λ-1.0)/3.0))`。这一条做了会很加分。\n\n**3）高光**：\n\n- `surfaceA = (90.0, 1.10, 16.0, 0.30)`。相对水晶：窄瓣指数翻倍以上、增益翻倍，宽瓣也抬。\n- rim：`surfaceB.xy = (4.5, 0.55)`，强而窄。\n- **有色偏，但不是干涉色，是金属染色**：金属的反射率本身带色（铝偏中性，金/银/玫瑰金带色），且按 Schlick 向白收敛。用 `F0 = tint0.rgb`，`F = F0 + (1-F0)*pow(1-cosI,5)`，spec 乘 F。这和珠光的「加性干涉色」是完全不同的接法，别混。\n- **必须叠一层伪环境**，否则只剩一个白点：\n  ```metal\n  float3 env = fakeEnv(n, skyCol, groundCol);\n  rgb += envReflect * F * env;\n  ```\n  `envReflect` 起始值 0.45。\n- 另外补一条：即使真实的铬球，出厂本体也不是完美镜面，真正的镜面观感来自额外的亮光喷雾（Pairing with a balloon shine product can achieve that full mirror-like metallic effect）。所以正确的心智模型是**有色金属层 + 一层清漆**的双层 BRDF：窄瓣用白色（清漆），宽瓣用金属 tint。这比单层好看很多，而且只多一行。\n\n**4）纹理**：不需要。\n\n**5）Uniforms**：`extra.y = 3`，`surfaceC = (0.0, 0.0, 0.45, 0.0)`，`tint0.rgb = 金属基色`（银 `(0.95,0.96,0.97)`、金 `(1.00,0.78,0.34)`、玫瑰金 `(0.95,0.70,0.62)`）。\n\n---\n\n## 6. 玛瑙\n\n**1）观感目标**：球皮里沉着不规则的流纹，宽带夹细丝、沿经线走向、在球嘴收敛、边界全部晕开，每一只都不一样；外面再罩一层无色透明胶皮贡献高光泽的玻璃质感。\n\n依据：两条独立中文来源都强调纹路随机且外层有一层透明胶皮；工艺是模具二次浸胶（These balloon molds are dipped twice to create unique patterns of swirls and lines），纹路是流体拖曳形态；婚礼纪的说法是「具有玻璃质感和鲜艳的色彩」，所以**光泽档位应该复用水晶那套而不是哑光**。\n\n**2）不透明度**：不透明的彩色纹路层 + 透明外皮，所以比哑光稍微能透一点，但远不如水晶。\n\n- `material = (1.45, 1.00, 1.65, 0.45)`\n- `kThin = 0.18`\n\n**3）高光**：基本复用水晶，因为外层那层透明胶皮就是水晶乳胶。\n\n- `surfaceA = (40.0, 0.55, 8.0, 0.13)`。窄瓣增益从 0.62 略降到 0.55，因为外皮下面还有一层花纹在散射。\n- rim 同水晶：`surfaceB.xy = (3.0, 0.18)`。\n- 无色偏。\n- **关键一条**：`spec` 不要乘 albedo。这样高光落在最外层、纹路在高光下面被照亮但不被高光切断，就近似出了「高光层与颜色层分离」的纵深感，这正是玻璃感的来源。\n\n**4）纹理**：**需要**。完整代码见第 9 节。\n\n三条几何上的硬约束（做错了会立刻不像气球）：\n\n- **走向是经线方向**（球嘴到球顶），在球嘴附近挤成一束。横向环带（土星环那种）是错的。\n- **没有同心环**。天然玛瑙石确实是同心圆构造，但气球玛瑙是拔模剪切拖出来的，所有官方描述只说 swirls / lines / marble，一处都没提同心环。照抄石头会立刻失真。\n- **没有硬边**。色与色之间全部是 smoothstep 羽化的扩散边界，过渡带宽必须明显大于 0，不能用 step。看到 1688 标题里的「印刷/印花/油漆」不要当真，那是商家为了被搜到写的话术。\n\n**octave 只开 2~3 个。** 2~3 个 octave 得到平滑、大开大合的脉络（抛光大理石感），5~8 个会加入细节变成花岗岩。乳胶玛瑙球是浸渍出来的大漩涡、几乎没有细碎纹理。这是最容易调错的参数。\n\n**颜色是「一个饱和主色 + 白」，白永远在场**，因为工艺上第二种胶就是白胶，不是设计选择。不要做成同色系深浅（深蓝配浅蓝是错的）。主色相当饱和，接近标准色而不是马卡龙色。\n\n**5）Uniforms**：`extra.y = 4`，`patternA = (5.0, 11.0, 3.2, 3.6)`，`patternB = (seedX, seedY, 2.4, 0.55)`，`tint0.rgb = 主色`。底色（白）用现有的 color 通道。\n\n---\n\n## 7. 彩云\n\n**1）观感目标**：和玛瑙同一套纹路，只是同时有3到6个互相对比的色相在球面上晕染互渗，仍然经线走向、仍然在球嘴收敛、仍然混白。\n\n依据：义乌购同一商品页里「12寸彩云气球100个 ¥36.50」和「12寸混玛瑙气球100个 ¥36.50」并排同价，卖家自己就把这两个词当同一件货卖；1688标题经常把「彩云 / 云彩 / 玛瑙 / 大理石纹」四个词串在一条标题上；英文对应 Rainbow Agate，Amazon 该品类的一个色号就直接叫 clouds。需求方说的「彩云=多色玛瑙」不仅对，而且比字面更精确。\n\n**所以：彩云不需要独立实现，它就是玛瑙把色数从2扩到4。不要为彩云另写一套更柔的噪声。**\n\n**2）不透明度**：与玛瑙完全相同。`material = (1.45, 1.00, 1.65, 0.45)`，`kThin = 0.18`。\n\n**3）高光**：与玛瑙完全相同。`surfaceA = (40.0, 0.55, 8.0, 0.13)`，`surfaceB.xy = (3.0, 0.18)`，无色偏。\n\n**4）纹理**：需要，与玛瑙同一个 `agateField()`，只是把两色 mix 换成四色 ramp。\n\n**这一档唯一的新风险是颜色会变脏。** 根因明确：在 sRGB 里直接 mix 两个高饱和色，中点会穿过去饱和的灰（蓝到黄经过灰、红到绿经过棕），因为 RGB 描述的是屏幕硬件而不是感知。多色 ramp 每多一个色标就多一个脏中点。\n\n**我推荐的解法是窄过渡分段 smoothstep（研究里的方案C），不是 Oklab 插值。** 理由：真实多色玛瑙球的观感本来就是「几块颜色互相卷入」而不是连续渐变，每段过渡只有 0.08 宽，中点停留时间极短，即使在 sRGB 里插值也看不出脏色。这既最便宜又最像实物。Oklab 留给以后真要做连续渐变时再上。\n\n**必须加抖动。** 低对比度的大面积渐变在 8bit 输出上一定会带状化。用 Jorge Jimenez 的 interleaved gradient noise，2 条指令。两个坑：\n\n- 抖动要用 **屏幕坐标**（`[[position]]`），不能用 material-space uv，否则抖动会跟着气球形变一起动，变成可见的爬行纹理。\n- 你们是**预乘 alpha**，所以抖动要加在预乘之后的 rgb 上并乘以 a：`rgb += a * dither`，否则半透明区域的抖动幅度会被放大。\n\n**5）Uniforms**：`extra.y = 5`，`patternA`/`patternB` 同玛瑙，`tint0/tint1/tint2` 三个花纹色。\n\n---\n\n## 8. 完整的 Metal 代码\n\n直接粘进你们的 `.metal` 文件。全部 `inline`，无外部依赖，`uv` 就是 `in.uv`。\n\n```metal\n#include <metal_stdlib>\nusing namespace metal;\n\n// ==================== 噪声基础 ====================\n\n// 无 sin 版 hash：fract(sin(...)) 那套依赖 sin 的低位，\n// 跨 GPU 不保证一致；这版在 Apple GPU 上更稳。\ninline float hash21(float2 p) {\n    p = fract(p * float2(123.34, 456.21));\n    p += dot(p, p + 45.32);\n    return fract(p.x * p.y);\n}\n\n// 2D value noise + IQ 五次 Hermite 插值。\n// 五次多项式 6t^5-15t^4+10t^3 在格点处一阶二阶导都为零，\n// 消掉了线性插值会看到的网格棱。多花两次乘加，值得。\ninline float vnoise(float2 p) {\n    float2 i = floor(p);\n    float2 f = fract(p);\n    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);\n    float a = hash21(i);\n    float b = hash21(i + float2(1.0, 0.0));\n    float c = hash21(i + float2(0.0, 1.0));\n    float d = hash21(i + float2(1.0, 1.0));\n    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);\n}\n\n// 3 octave fbm，增益 0.58。\n// 玛瑙球务必只开 2~3 octave：多了会从「抛光大理石」变成「花岗岩」。\n// 结果归一化到 [0,1]。\ninline float fbm3(float2 p) {\n    const float g = 0.58;\n    float v = 0.0;\n    float a = 1.0;\n    float norm = 0.0;\n    for (int i = 0; i < 3; ++i) {\n        v += a * vnoise(p);\n        norm += a;\n        p *= 2.0;\n        a *= g;\n    }\n    return v / norm;\n}\n\n// ==================== 玛瑙 / 彩云纹路 ====================\n\n// 域扭曲后的条带场，返回 [0,1]。\n//   uv        : material-space uv，随形变不变（关键，绝不能用屏幕坐标）\n//   seed      : 逐球随机种子，见第 10 节\n//   bandFreq  : 条带频率向量。方向决定纹路走向，模长决定密度。\n//               若 uv.x 是环向、uv.y 是喉道到顶，则 bandFreq 主分量放 x，\n//               条带自然沿经线走且在喉道收敛（喉道环向周长小）。\n//               起始值 (5.0, 11.0)。\n//   noiseFreq : fbm 采样频率，起始值 3.2\n//   warp      : 域扭曲强度，起始值 3.6（0 = 纯直条纹）\n//   sharp     : 条带锐度，起始值 2.4（1 最柔，6 最硬）\ninline float agateField(float2 uv,\n                        float2 seed,\n                        float2 bandFreq,\n                        float noiseFreq,\n                        float warp,\n                        float sharp)\n{\n    float2 p = uv * noiseFreq + seed;\n\n    // 一层域扭曲。域扭曲在数学上就是在模拟一次混合流动的结果，\n    // 所以它不只是「看起来像」浸胶拖曳，它就是。\n    // 偏移常数没有数学意义，只为让两次 fbm 取值互不相关。\n    float2 q = float2(fbm3(p),\n                      fbm3(p + float2(5.2, 1.3)));\n    float t = fbm3(p + warp * q);\n\n    // 被扰动的正弦层理。取 abs 让正负两半都成亮带，\n    // 产生玛瑙特有的成对镜像条带。\n    float axis = dot(uv, bandFreq);\n    float s = abs(sin(3.14159265 * (axis + 2.0 * t)));\n\n    // 边界必须羽化。真实玛瑙球找不到一条矢量式硬边，\n    // 宽带中心最饱和、往两侧渐变到底色。\n    return pow(saturate(s), max(sharp, 0.25));\n}\n\n// 玛瑙：主色 + 白（白永远在场，工艺上第二种胶就是白胶）\ninline float3 agateAlbedo(float baseWhite3, float t, float3 mainColor, float3 whiteColor) {\n    return mix(whiteColor, mainColor, t);\n}\n\n// 彩云：窄过渡分段 ramp。\n// 每段过渡宽 2*w（w 起始 0.04），中点停留极短，\n// 所以即使在 sRGB 里插值也几乎看不到脏中点。\n// 这比 Oklab 便宜得多，而且更像真实的多色玛瑙（几块颜色互相卷入）。\ninline float3 cloudAlbedo(float t,\n                          float3 c0, float3 c1, float3 c2, float3 c3,\n                          float w)\n{\n    float3 col = c0;\n    col = mix(col, c1, smoothstep(0.30 - w, 0.30 + w, t));\n    col = mix(col, c2, smoothstep(0.55 - w, 0.55 + w, t));\n    col = mix(col, c3, smoothstep(0.78 - w, 0.78 + w, t));\n    return col;\n}\n\n// ==================== 珠光：薄膜干涉 ====================\n\ninline float3 bump3y(float3 x, float3 yoffset) {\n    float3 y = 1.0 - x * x;\n    return saturate(y - yoffset);\n}\n\n// spectral_zucconi6：波长 -> RGB 的六项解析拟合。\n// 比查 LUT 便宜、比 hue-shift 准，无贴图无分支。\ninline float3 spectralZucconi6(float w) {\n    float x = saturate((w - 400.0) / 300.0);\n    const float3 c1 = float3(3.54585104, 2.93225262, 2.41593945);\n    const float3 x1 = float3(0.69549072, 0.49228336, 0.27699880);\n    const float3 y1 = float3(0.02312639, 0.15225084, 0.52607955);\n    const float3 c2 = float3(3.90307140, 3.21182957, 3.96587128);\n    const float3 x2 = float3(0.11748627, 0.86755042, 0.66077860);\n    const float3 y2 = float3(0.84897130, 0.88445281, 0.73949448);\n    return bump3y(c1 * (x - x1), y1) + bump3y(c2 * (x - x2), y2);\n}\n\n// 珠光干涉色。\n//   cosI      : dot(n, V)，2D 正交下 V=(0,0,1) 所以就是 n.z\n//   filmNM    : 膜厚（纳米），起始 380\n//   lambda    : 拉伸比。除以它 = 拉伸变薄 -> OPD 变小 -> 色相蓝移，\n//               「用力吹大的气球边缘泛青」免费出现。\n// order 取 3 就够，再多只是把颜色推向白。\ninline float3 pearlIridescence(float cosI, float filmNM, float lambda, float boundaryDist) {\n    const float n2 = 1.45;\n\n    // 轮廓处膜更薄，中心更厚\n    float d = filmNM / max(lambda, 0.5) * mix(0.75, 1.0, boundaryDist);\n\n    float sinI2 = 1.0 - cosI * cosI;\n    float cosT  = sqrt(max(0.0, 1.0 - sinI2 / (n2 * n2)));\n    float u     = 2.0 * n2 * d * cosT;   // 光程差 OPD\n\n    float3 irid = float3(0.0);\n    for (int m = 1; m <= 3; ++m) {\n        irid += spectralZucconi6(u / (float(m) + 0.5));  // +0.5 = 单侧相移\n    }\n    return saturate(irid);\n}\n\n// ==================== 哑光：Oren-Nayar ====================\n\n// 相对 Lambert：表面显得更平、边缘变暗更少、整体对比更低，\n// 掠射回散射有峰。哑光不是「把 Lambert 调暗」，是「把明暗梯度压平」。\n// 2D 正交下 V=(0,0,1)，NdotV 就是 N.z，整个式子塌成几条 mad。\n// sigma 起始 0.6。\ninline float orenNayarDiffuse(float3 L, float3 V, float3 N, float sigma) {\n    float NdotL = dot(N, L);\n    float NdotV = dot(N, V);\n    float LdotV = dot(L, V);\n\n    float s = LdotV - NdotL * NdotV;\n    float t = (s <= 0.0) ? 1.0 : max(max(NdotL, NdotV), 1e-4);\n\n    float sigma2 = sigma * sigma;\n    float A = 1.0 + sigma2 * (0.5 / (sigma2 + 0.33));\n    float B = 0.45 * sigma2 / (sigma2 + 0.09);\n\n    return max(0.0, NdotL) * (A + B * s / t);\n}\n\n// ==================== 金属：伪环境 ====================\n\n// 2D 无环境贴图下的替代品。这不是镜面反射，\n// 只是一条按法线方向变化的双色渐变加一个热点。\n// 见第 10 节的预警。\ninline float3 fakeEnv(float3 n, float3 skyCol, float3 groundCol) {\n    float up = n.y * 0.5 + 0.5;\n    float3 env = mix(groundCol, skyCol, up);\n    float hot = pow(saturate(n.x * 0.55 + n.y * 0.45 + 0.35), 10.0);\n    return env + float3(hot * 0.6);\n}\n\n// ==================== 抖动 ====================\n\n// Jorge Jimenez 的 interleaved gradient noise，2 条指令。\n// 必须传屏幕坐标（[[position]].xy），不能传 material-space uv，\n// 否则抖动会跟着气球形变一起爬。\n// 不要用 Bayer 有序抖动，固定图案人眼很容易察觉。\ninline float igNoise(float2 fragCoord) {\n    return fract(52.9829189 * fract(dot(fragCoord, float2(0.06711056, 0.00583715))));\n}\n\n// ==================== 小工具 ====================\n\ninline float3 desaturate(float3 c, float k) {\n    float l = dot(c, float3(0.2126, 0.7152, 0.0722));\n    return mix(float3(l), c, k);\n}\n```\n\n### 片元主函数骨架\n\n```metal\nfragment float4 balloonFragment(VertexOut in [[stage_in]],\n                                constant Uniforms &u [[buffer(0)]])\n{\n    float3 n = normalize(float3(in.normal.xy, max(in.normal.z, 1e-3)));\n    const float3 V = float3(0.0, 0.0, 1.0);\n    float cosI = saturate(n.z);\n    int kind = int(u.extra.y + 0.5);\n\n    // ---------- 1. 体色 ----------\n    float3 albedo = u.color.rgb;\n    if (kind == 4 || kind == 5) {\n        float t = agateField(in.uv, u.patternB.xy, u.patternA.xy,\n                             u.patternA.z, u.patternA.w, u.patternB.z);\n        // 纹路随局部拉伸淡出：色素在球皮里，壁薄则单位面积色素少\n        float fade = saturate(pow(1.0 / max(in.lambda, 1.0), u.patternB.w));\n        t = mix(0.5, t, fade);\n        albedo = (kind == 4)\n               ? mix(u.color.rgb, u.tint0.rgb, t)\n               : cloudAlbedo(t, u.color.rgb, u.tint0.rgb, u.tint1.rgb, u.tint2.rgb, 0.04);\n    }\n    // 珠光/哑光的掺白与降饱和\n    albedo = mix(desaturate(albedo, (kind == 2) ? 0.80 : 0.85),\n                 float3(1.0), u.surfaceC.w);\n\n    // ---------- 2. 漫反射 ----------\n    float diff = (kind == 2) ? orenNayarDiffuse(L, V, n, u.surfaceB.z)\n                             : saturate(dot(n, L));\n\n    // ---------- 3. 高光双瓣 ----------\n    float nh = saturate(dot(n, H));\n    float spec = pow(nh, u.surfaceA.x) * u.surfaceA.y\n               + pow(nh, u.surfaceA.z) * u.surfaceA.w;\n    spec *= u.extra.x;\n\n    // ---------- 4. rim ----------\n    float rim = pow(1.0 - cosI, u.surfaceB.x) * u.surfaceB.y;\n\n    // ---------- 5. 材质专属叠加 ----------\n    float3 specColor = float3(1.0);\n    if (kind == 1) {                              // 珠光：加性干涉色 + Fresnel 遮罩\n        float3 irid = pearlIridescence(cosI, u.surfaceC.x, in.lambda, in.boundaryDistance);\n        float mask = 0.15 + 0.85 * pow(1.0 - cosI, 5.0);\n        specColor += irid * mask * u.surfaceC.y;\n    } else if (kind == 3) {                       // 金属：F0 染色 + 伪环境\n        float3 F0 = u.tint0.rgb;\n        float3 F  = F0 + (1.0 - F0) * pow(1.0 - cosI, 5.0);\n        specColor = F;\n        rim *= 1.0;\n        // 金属反射随拉伸减弱：铝片被稀释、取向被打乱\n        float lamFade = mix(1.0, 0.65, saturate((in.lambda - 1.0) / 3.0));\n        spec *= lamFade;\n        // 伪环境单独加，不乘 albedo\n    }\n\n    // ---------- 6. 不透明度（material.xyzw 不变，只是每材质填不同值）----------\n    float a = computeAlpha(in, u.material);       // 你们现有的那套\n    a *= pow(saturate(1.0 / max(in.lambda, 1.0)), u.surfaceB.w);   // λ 减薄\n    a = saturate(a);\n\n    // ---------- 7. 合成（预乘 alpha）----------\n    float3 rgb = albedo * diff * a;\n    float g = (0.35 + 0.65 * a);\n    rgb += (spec * specColor + rim) * g;\n    if (kind == 3) rgb += u.surfaceC.z * specColor * fakeEnv(n, skyCol, groundCol) * a;\n\n    // ---------- 8. 抖动（彩云必须，其余可选）----------\n    // 预乘 alpha 下要乘 a，否则半透明区抖动幅度被放大\n    rgb += a * ((1.0 / 255.0) * igNoise(in.position.xy) - (0.5 / 255.0));\n\n    return float4(rgb, a);\n}\n```\n\n### Swift 侧需要传的参数汇总\n\n```swift\nstruct MaterialPreset {\n    var kind: Int32              // -> extra.y\n    var specularGain: Float      // -> extra.x（现有）\n    var material: SIMD4<Float>   // 不透明度四件套（现有字段，只是换值）\n    var surfaceA: SIMD4<Float>   // specExpN, specGainN, specExpW, specGainW\n    var surfaceB: SIMD4<Float>   // rimPow, rimGain, orenSigma, kThin\n    var surfaceC: SIMD4<Float>   // filmNM, iridGain, envReflect, chalk\n    var patternA: SIMD4<Float>   // bandFreq.x, bandFreq.y, noiseFreq, warp\n    var patternB: SIMD4<Float>   // seed.x, seed.y, sharp, patFade\n    var tint0: SIMD4<Float>      // 玛瑙主色 / 彩云色1 / 金属 F0\n    var tint1: SIMD4<Float>      // 彩云色2\n    var tint2: SIMD4<Float>      // 彩云色3\n}\n```\n\n### 六档预设速查表\n\n| | material (x,y,z,w) | surfaceA | surfaceB | surfaceC | 纹理 |\n|---|---|---|---|---|---|\n| 水晶 | 1.00, 1.00, 1.00, 1.00 | 40, 0.62, 8, 0.13 | 3.0, 0.18, 0, 0.28 | 0,0,0,0 | 无 |\n| 珠光 | 1.55, 1.00, 1.85, 0.35 | 30, 0.42, 5, 0.26 | 2.2, 0.30, 0, 0.12 | 380, 0.10, 0, 0.08 | 无 |\n| 哑光 | 1.75, 0.95, 2.10, 0.15 | 8, 0.07, 2.5, 0.05 | 1.8, 0.06, 0.60, 0.08 | 0, 0, 0, 0.14 | 无 |\n| 金属 | 1.80, 0.95, 2.15, 0.10 | 90, 1.10, 16, 0.30 | 4.5, 0.55, 0, 0.05 | 0, 0, 0.45, 0 | 无 |\n| 玛瑙 | 1.45, 1.00, 1.65, 0.45 | 40, 0.55, 8, 0.13 | 3.0, 0.18, 0, 0.18 | 0,0,0,0 | 有 |\n| 彩云 | 1.45, 1.00, 1.65, 0.45 | 40, 0.55, 8, 0.13 | 3.0, 0.18, 0, 0.18 | 0,0,0,0 | 有 |\n\n玛瑙/彩云共用：`patternA = (5.0, 11.0, 3.2, 3.6)`，`patternB = (seed.x, seed.y, 2.4, 0.55)`。\n\n**成本估算**：水晶和哑光相对现状约 +5 条指令；珠光 +约40（三次 spectralZucconi6）；玛瑙/彩云 +约90（3次 fbm × 3 octave ≈ 9 次 vnoise）。2D 全屏气球的片元量很小，M 系列 GPU 完全吃得下。真要省，玛瑙的域扭曲砍掉 `q` 只保留单层也已经很像了，能砍掉三分之一。\n\n---\n\n## 9. 玛瑙的纹路种子：逐气球随机\n\n**结论：逐气球随机，但种子要持久化到气球模型里，不要每帧从位置 hash 出来。**\n\n理由三条：\n\n1. **这是品类的定义性特征，不是可选项。** 所有来源都把唯一性当卖点在写：each pattern is unique to the dipping process、no two balloons are ever exactly the same；中文侧「每一个气球都是独一无二的」「每一只球的纹路都不一样」。物理原因是浸胶是流体过程，随机性来自液面上胶的瞬时分布，不可复制。做成逐颜色预设固定，等于把「玛瑙」这个品类最核心的东西删掉了。\n\n2. **人眼对重复图案极其敏感。** 桌面上摆5只同色玛瑙球，如果纹路完全一致，会立刻读成「贴了同一张图」，比纹路本身不够好看破坏力大得多。而逐球随机的代价只是 `patternB.xy` 这两个 float。\n\n3. **随机的不只是相位，还要包括条带数量和弯曲度。** 实拍图上一只球通常4到8条主带，不同球的主带条数本身就不一样。所以建议从种子再派生两个抖动量：\n   ```swift\n   let s = SIMD2<Float>(Float.random(in: 0..<64), Float.random(in: 0..<64))\n   let jitter = hash(s)                       // [0,1)\n   patternA.x = 5.0  * (0.75 + 0.5 * jitter)  // 条带密度抖动 ±25%\n   patternA.w = 3.6  * (0.8  + 0.4 * jitter2) // 扭曲强度抖动\n   ```\n\n**关于持久化。** 种子必须在气球创建时生成一次、存进气球的数据模型并随存档序列化。绝不能用 `hash(balloonWorldPosition)`：气球会被拖动、会被重模拟，那样花纹会跟着位置跳变，看起来像纹路在球皮上滑动，比重复图案更糟。\n\n**建议额外暴露一个「锁定种子」开关**（设置面板里塞进玛瑙材质的折叠区）。两个用处：截图和录屏时能复现同一只球，回归测试时能做像素对比。默认关闭。\n\n---\n\n## 10. 彩云的多色从哪里取\n\n**结论：用户设一个主色，程序推出其余3色，外加一个「色域宽度」滑杆。不要让用户配颜色列表，但保留高级模式可覆盖。**\n\n理由：\n\n1. **符合市场心智。** 玛瑙在1688上是按单色分 SKU 卖的（紫色玛瑙、粉色玛瑙、蓝色玛瑙、黄色玛瑙、黑色玛瑙），用户的心智是「我选一只球的颜色」。彩云对应的是「混玛瑙」，卖点是**随机**而不是**我配的那几个色**。让用户去配4个颜色，是把一个「选颜色」的操作变成「做配色设计」，设置面板复杂度暴涨，而且绝大多数用户会配出脏色。\n\n2. **白永远在场是结构性的，不是设计选择。** 工艺上第二种胶就是白胶，所以四色里必须有一档是接近白的。这个不该交给用户，它应该是硬编码的。\n\n**推荐的 Swift 侧推色逻辑**（在 OKLCh 里做，理由见下）：\n\n```swift\n// baseColor: 用户选的主色\n// spread:    「色域宽度」滑杆，20°~70°，默认 42°\nfunc cloudPalette(from base: SIMD3<Float>, spread: Float) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {\n    var lch = oklchFromLinearSRGB(base)      // (L, C, h)\n\n    // c0：底色，接近白但带一丝主色（对应白胶）\n    let c0 = linearSRGBFromOklch(SIMD3(min(lch.x + 0.28, 0.97), lch.y * 0.12, lch.z))\n\n    // c1：主色本身\n    let c1 = base\n\n    // c2 / c3：色相环上一正一负偏移，L/C 各做轻微起伏，\n    // 避免四个色标明度一样导致纹路读不出层次\n    let c2 = linearSRGBFromOklch(SIMD3(lch.x * 1.08, lch.y * 0.88, lch.z + spread))\n    let c3 = linearSRGBFromOklch(SIMD3(lch.x * 0.90, lch.y * 1.05, lch.z - spread * 0.7))\n\n    return (c0, c1, c2, c3)\n}\n```\n\n三个要点：\n\n- **必须在 OKLCh 而不是 HSV 里旋色相。** HSV 的色相环在感知上极不均匀（黄色区域挤、青色区域松），旋转固定角度会得到明度乱跳的四个色。OKLCh 是为感知均匀设计的，旋色相时明度和饱和度保持稳定。这一步在 CPU 侧做，片元里完全不需要色彩空间转换，零成本。\n- **`spread` 不要开太大。** 超过 90° 会出现互补色并置，中间的窄过渡带即使很窄也会读成脏。42° 左右得到的是「相邻色相柔和过渡」，才像云，不像彩虹糖。\n- **不要用 IQ 余弦调色板。** 它确实优雅（结构上不会出现脏中点），但它的色相循环太均匀，看起来像塑料彩虹膜，而且难以从用户选的主色锚定过去。窄过渡 ramp 更像实物且更可控。\n\n**高级模式**：在玛瑙/彩云的折叠区底部放一个「自定义配色」开关，打开后露出3个取色器直接写 `tint0/1/2`。给愿意折腾的人一条路，但不放在主路径上。\n\n**一个命名上的坑要避开。** 婚礼纪把「彩云气球」又叫「渐变色气球」，它说的「渐变」指颜色随机过渡，**不是** ombre/gradient 那种一只球上从深到浅的单向渐变。真正的 ombre 球在中文里叫「渐变球」，是另一种东西。设置项文案里不要出现「渐变」两个字，用「彩云」或「多色玛瑙」。\n\n---\n\n## 11. 要提前告诉需求方的三件事\n\n### （1）金属/铬在 2D、无环境贴图下做不好，这是结构性的，不是调参能解决的\n\n**问题的本质**：铬球的观感 100% 来自环境镜面反射。中文书对铬金属色的定义是「比金属色有更强的金属质感，且完全不透明」，Qualatex 的官方描述是 reflective surfaces、mirror-like。人眼判断「这是金属」的依据不是高光多亮，而是**球面上能照出周围的东西**：桌面的颜色、窗户的亮块、旁边那只红气球的影子。\n\n你们的场景是 2D 正交、没有环境贴图、法线是从 centerness 推出来的伪法线。这意味着：\n\n- 没有可采样的环境，反射项只能是一条按 `n` 变化的程序化渐变\n- 正交投影下相机不动、球不转，所以**反射内容永远不会随视角变化**，而「转动时反射画面跟着流动」恰恰是金属最强的识别线索\n- 伪法线是从到轮廓的距离推出来的，球面上没有真实的曲率细节，反射不会有任何「被曲面挤压拉伸」的形变\n\n**能做到的上限**：一个很亮、很锐、带金属色偏、上下有明暗渐变的高光球。那看起来会像**打了亮光的塑料**或者**电镀 ABS**，不会像铬。\n\n**三条缓解措施，按性价比排序：**\n\n1. **双层 BRDF（必做，几乎免费）。** 窄瓣用白色当清漆、宽瓣用金属 tint 当金属层。这在物理上也是对的：真实铬球本体不是完美镜面，镜面观感一部分来自额外喷的亮光剂。做了之后金属感能提升一档。\n2. **拿桌面背景色当伪环境（推荐）。** 你们是桌面模拟器，背景色是已知的。把 `groundCol` 设成桌面色、`skyCol` 设成稍亮的冷色，再在 `n.xy` 方向加一个跟随光源的热点。这会让球「反射出它所在的环境」，虽然是假的但方向对。\n3. **真伪反射需要额外一个 pass。** 采样 framebuffer 做屏幕空间反射在理论上可行，但你们是预乘 alpha 的 source-over 混合，片元里拿不到 backdrop。要做就得先把背景和其他气球渲到一张离屏纹理，再在金属球的 pass 里按 `n.xy` 偏移采样它。这是一个真实的架构改动，工作量远大于其余五种材质加起来。**如果需求方对金属的期望是「像真的铬气球」，这个 pass 就是必须的，应该单独立项。**\n\n**建议的沟通话术**：金属这一档先按方案1+2做，交付一个「高亮金属塑料」级别的效果给需求方看，让他们判断够不够。不要在没确认之前就去做屏幕空间反射。\n\n### （2）珠光的「随角异色」在正交 2D 下天然缺失，只剩静态色偏\n\n珠光的定义性特征之一是随角异色（goniochromatism）：转动球时边缘泛出的冷暖偏移会流动。这个特征的载体是**视角变化**。\n\n你们是正交投影、相机固定、球也不会自转。结果是薄膜干涉算出来的色偏会**静态地贴在轮廓上**，永远不动。它仍然会让球看起来更有质感（比没有强），但「转一下看它变色」这个体验做不到。\n\n**部分补偿**：色偏挂在 λ 上（拉伸变薄则蓝移）。这样吹气和放气的过程中色偏会真的流动，算是把「随角异色」换成了「随充气异色」。物理上也站得住（橡胶拉伸体积守恒 → 膜变薄 → OPD 变小 → 蓝移）。这条我强烈建议做，它是这次调研里性价比最高的一条。\n\n另外提醒需求方一句：如果他们说「珠光」时脑子里想的是彩虹翻色那种效果，那是**铝箔球（iridescent foil）**，不是乳胶珠光。行业里 iridescent 被明确归给铝箔球，乳胶球做强彩虹会立刻不像乳胶。这个期望差要在动手前对齐。\n\n### （3）玛瑙的「双层结构」只能近似\n\n真实玛瑙球是彩色纹路层外面罩一层无色透明胶皮，所以纹路沉在一层薄皮底下，高光落在最外层、纹路在高光下面被照亮但不被高光切断，边缘处纹路还会被这层皮轻微折射得更柔。\n\n单层 shader 里我们只能靠「spec 不乘 albedo」来近似出高光层与颜色层的分离感，拿不到那点折射带来的边缘柔化。这个损失很小，我不建议为它做第二层，但如果后续需求方说「玛瑙看起来花纹太浮在表面」，根因就在这里，解法是在 `boundaryDistance` 小的区域对 `agateField` 的 uv 做一个微小的法线方向偏移（伪折射），一行的事。\n\n### 最后一条与实现无关但值得转达\n\n2026年的气球市场趋势里哑光需求第一次排到第一，chrome 作为点缀第二，珠光在下滑。如果四种材质要分两期做，**建议第一期做哑光和玛瑙**：哑光是六种里改动最小、收益最直观的（只改参数加一个 Oren-Nayar），玛瑙是视觉冲击最大的。珠光和金属放第二期，正好给上面两条预警留出对齐时间。",
    "research": [
      {
        "findings": [
          {
            "topic": "珠光气球的定义：标准色胶料 + 珠光粉（这是中文市场唯一被反复转载的权威描述）",
            "appearance": "外观上=一只不透明的标准色气球，表面罩了一层「更亮」的光泽。中文原话：珠光色是「在标准色的基础上添加了珠光粉，在阳光或灯光下，看起来会比较闪亮」；「珠光球反光度比普通球强，看起来会比普通球亮一些」。反过来「普通球在色彩上比珠光球鲜艳」——珠光球的本体色相比标准球偏淡、偏奶白，饱和度被压低。对渲染的含义：底色用标准色但把饱和度降 10~20%、明度抬一点（像掺了一点半透明白粉），再叠一层广域柔光。",
            "cause": "珠光粉（云母基珠光颜料）是半透明的片状薄片，遮盖力弱（行业数据：珠光粉用量 2~5% 即可，但「侧重装饰性，遮盖力较弱」，弱于铝粉）。它不替换底色，而是漂浮在底色之上散射光线，所以既加了亮度、又冲淡了纯色。",
            "source": "https://m.imarket.qq.com/read/1038493653/7（《派对与节庆场景制作基础实战：气球篇》第2章 气球基础知识）；https://blog.sina.com.cn/s/blog_7d04fc620100s5sf.html（乳胶气球基础知识）；https://www.sohu.com/a/366750167_120021260"
          },
          {
            "topic": "珠光气球是不透明的，不是半透明——这一点决定它和现有「水晶／透明乳胶」观感是两条完全不同的路",
            "appearance": "珠光球不透光。中文体系把乳胶气球「从色泽上分为标准色、珠光色、水晶色、荧光色四大类」，珠光色与水晶色是并列且互斥的两类：水晶气球才是「透明的气球，表面有水晶般的纹路」。英文行业分类说得更直白：Pearl 系「are opaque like the Fashion colors」，而 Jewel/Crystal 系「much more transparent … are translucent」；Qualatex Pearl Ruby Red 被明确标注 opaque, not see through。对渲染的含义：珠光材质必须关掉次表面透射／背光穿透，气球背面的轮廓和内部结构不应透出来。",
            "cause": "珠光色的底子就是不透明的标准色胶料，珠光粉只是加在它上面的效果层；而水晶色是本身不加钛白等遮盖性填料的透明胶料。两者是配方层面的差别，不是同一配方调光泽度。",
            "source": "https://www.sohu.com/a/366750167_120021260（「从色泽上分为标准色、珠光色、水晶色、荧光色四大类」）；https://balloonacyonline.com/types-of-balloons/（Fashion/Jewel/Pearl/Metallic/Chrome 五类，经 WebSearch 摘出原文）；https://support.bargainballoons.com/support/solutions/articles/27000069256-（Qualatex Pearl 不透光）"
          },
          {
            "topic": "高光形态：珠光是「一大片柔光」，不是一个小亮点——这是珠光与现有水晶／未来铬光最关键的视觉分界",
            "appearance": "珠光的高光是一条宽而柔、边缘糊掉的绸缎状光带，沿气球曲面铺开，中心亮但没有锐利的白核；同时整个球面有一层低强度的底噪式泛光（不是纯 Lambert 漫反射，是带方向性的柔性反射）。颗粒度决定柔硬：细颗粒珠光粉 →「丝绢光泽」，粗颗粒 → 明显的闪烁颗粒感／金属闪。派对气球常用的是偏细的那档，所以应该做成柔光而不是碎闪。对渲染的含义：Blinn-Phong 的指数要压得很低（宽 lobe），高光强度中等，再加一层沿法线方向的 sheen/fresnel 边缘泛光；千万不要用水晶材质那种小而硬的镜面点。",
            "cause": "珠光粉是片状云母，在成膜时「粒子与表面呈平行性排列，因光线的多重反射、折射就可产生优美的珍珠光泽」。多层界面的多次反射把本应集中的镜面能量在角度上摊开了，又因为反射来自不同深度的界面，观感上带「深度感和层次感」，而不是单一表面的一次性镜面反射。",
            "source": "https://blog.sina.com.cn/s/blog_17a64fd600102x22u.html（珠光粉构造：粒子与表面平行排列、多重反射折射）；https://news.cnpowder.com.cn/48694.html（「柔和的珍珠光泽」「光线的多重反射与干涉作用」）；https://www.163.com/dy/article/KHKDHUH30556HXE6.html（普通颜料「flat, uniform matte or gloss finish」vs 珠光的多维深度）"
          },
          {
            "topic": "色相漂移：有，但是「弱虹彩」，不是彩虹渐变——不要做成油膜／肥皂泡",
            "appearance": "珠光的颜色会随视角轻微偏移（随角异色 / goniochromatism），典型表现是在掠射角（气球边缘、离高光远的地方）泛出一点点冷色或暖色的偏移，而正对视线的区域保持本色。强彩虹效果属于珠光粉的另一个子类（「彩虹干扰色」「变色龙系列」，能显现如彩虹般幻彩、在不同角度折射出粉／紫／蓝的渐变），普通珠光气球用的不是这一档。对渲染的含义：给高光和边缘加一个随 N·V 变化的小幅度色相偏移（建议 ±10~20° 色相、低饱和度叠加），而不是整球扫一遍彩虹。若之后要做「彩云」，那才是往强干涉色方向推。",
            "cause": "珠光颜料靠薄膜干涉出色：云母上包覆的金属氧化膜厚度决定干涉色（包覆 TiO2 厚度 50-100nm 呈金色、100-150nm 呈红色、150-200nm 呈紫色，误差需控制在 ±5nm 内）。「由于干扰色随光及所观察的角度而变化，所以虹彩就呈现出来」。银白珠光用的是薄包覆、干涉色弱，所以只剩下亮度和微弱偏色。",
            "source": "https://www.sohu.com/a/969576223_122555115（珠光颜料全解析：三明治结构、包覆厚度与颜色、变色龙随角异色）；https://blog.sina.com.cn/s/blog_17a64fd600102x22u.html（「干扰色随光及所观察的角度而变化，所以虹彩就呈现出来」）；https://news.cnpowder.com.cn/48694.html（「双色和随角异色等效果」）"
          },
          {
            "topic": "表面纹路：珠光气球没有纹路，是均匀的",
            "appearance": "球面上没有任何可见的走向、斑块或脉络，珠光是整体均匀铺满的一层。它跟「玛瑙／大理石」类完全相反——后者才是靠可见的脉络纹路成立（水晶气球另有「表面有水晶般的纹路」的说法，但那是透明胶料本身的折射感，也不是印上去的花纹）。对渲染的含义：珠光材质不要接任何 noise/veining 贴图；如果一定要加细节，只能是极细、各向同性、低对比的微闪颗粒，尺度远小于高光带。",
            "cause": "珠光粉是在胶料中均匀分散的微米级片状颗粒，浸渍成型时随胶膜均匀铺展并平行于表面排列，工艺上没有产生宏观不均匀的机制；而玛瑙／大理石效果是靠多色胶料在模具上有意混流才做出来的。",
            "source": "https://m.imarket.qq.com/read/1038493653/7；https://blog.sina.com.cn/s/blog_17a64fd600102x22u.html（均匀平行排列）；水晶球纹路说法见 http://www.ch2222.com/ 与 https://zhuanlan.zhihu.com/p/102379181 的转载（经 WebSearch 摘要）"
          },
          {
            "topic": "关键分歧：在中文气球圈里，「金属色」历史上是珠光系列的一个子集，不是独立品类",
            "appearance": "传统中文说法里，金色和银色被当成「珠光球才有、普通球没有」的颜色：「珠光球颜色除了8种基本颜色，也有浅绿、浅蓝、浅紫等过渡色，此外珠光球还有普通球所没有的特别颜色：金色和银色。这两种颜色也称金属色。」也就是说老一代中文资料里问「珠光和金属是不是一回事」，答案接近「金属色就是珠光系列里的金银两色」。这与国际分类吻合：Metallic「have the same finish as the Pearl line … a bit of a shine」，只是色更深。",
            "cause": "两者当年用的是同一种效果颜料体系（珠光粉），只是银白珠光粉配深底色就成了「银」，金色干涉珠光粉就成了「金」。工艺同源，所以外观同源。",
            "source": "https://blog.sina.com.cn/s/blog_7d04fc620100s5sf.html；https://blog.sina.com.cn/s/blog_14f2e5ac80102zvq4.html（花艺气球培训：气球颜色和尺寸介绍）；https://balloonacyonline.com/types-of-balloons/"
          },
          {
            "topic": "现代中文市场已经把三档拆开了：珠光色 / 金属色 / 铬金属色，且用「透明度」来区分——这是最适合直接照抄进材质参数的一段",
            "appearance": "同一本中文气球书里三档并列：珠光色=「在标准色的基础上添加了珠光粉，在阳光或灯光下，看起来会比较闪亮」；金属色=「外观看上去带有金属质感，但会有些许透明的颜色」；铬金属色=「比金属色有更强的金属质感，且完全不透明的颜色，其效果非常高级」。三者的亮度阶梯是 珠光 < 金属 < 铬。对渲染的含义：珠光的反射率要明显低于铬光，且珠光的「亮」体现在大面积柔光而非小面积强反射；铬光才是环境镜面反射（能照出周围色块）。",
            "cause": "工艺换代：早期乳胶气球做金属效果「更多的采用珠光粉」，后来环保推进，「水性铝银浆自然而然成为了珠光的替代品」。铝银浆是实心铝片，走镜面反射；珠光粉走干涉，两者从此分成两种观感。",
            "source": "https://m.imarket.qq.com/read/1038493653/7；https://zhuanlan.zhihu.com/p/52260538（乳胶气球行业水性铝银浆的选择，经 WebSearch 摘出原文）"
          },
          {
            "topic": "珠光 vs 铬光的光学本质差异（决定 shader 该怎么分叉）",
            "appearance": "珠光：彩虹感／随角异色，柔和，有纵深，高光宽而朦胧，遮盖力弱所以底色透出来参与成色。铬光/金属：只有「单一亮度」的强镜面闪，高光紧凑锐利，遮盖力强所以几乎看不到底色，颜色靠金属本身。行业对比原话：珠光粉走「光的干涉反射——当光线照射到珠光粉表面时，会穿过外层的金属氧化物膜，在基材与膜的界面发生折射+反射」；金属粉走「光的镜面反射——金属粉的表面是光滑的金属单质，光线直接被镜面反射」；遮盖力金属粉>珠光粉。",
            "cause": "珠光=多层薄膜干涉（半透明片、多界面、能量在角度上分散、带波长选择性）；金属=单质铝片的一次性全波段镜面反射（能量集中、无波长选择性）。",
            "source": "https://www.sohu.com/a/959330682_122555115（珠光粉 vs 金属粉 6 大核心差异）；https://www.163.com/dy/article/KHKDHUH30556HXE6.html"
          },
          {
            "topic": "「铬光气球」这个中文词基本不存在，需求方给的词要做映射",
            "appearance": "检索不到「铬光气球」的实际商业用例。中文市场实际在用的是：铬金属色／铬色气球（1688 商品标题如「铬金属汽球」「2.8克圆形金属气球克铬色」）、金属气球、镜面气球、电镀气球。英文对应 Chrome / Reflex（Qualatex Chrome 线：反射表面、mirror-like，是五大 finish 里最亮的一档）。",
            "cause": "Chrome 是 2017 年后由国际品牌（Qualatex Chrome、Sempertex Reflex）带入的新品类，中文没有形成统一译名，工厂按「铬」字直译，零售端则常常笼统叫「金属气球」。",
            "source": "https://m.1688.com/baojia/-819j1r7b.html（铬金属装饰派对气球）；https://us.qualatex.com/en-us/products/latex-balloons/chrome-balloons/；https://m.imarket.qq.com/read/1038493653/7（「铬金属色」）"
          },
          {
            "topic": "珠光 vs 哑光：两者是对立的两端，可以直接作为四材质里两档的参数极值",
            "appearance": "哑光（亚光）气球：「漫反射」、不反光、光感柔和不刺眼、有磨砂感，「颜色饱和度低，色调很沉着」「暗暗地没有光泽」，拍照不反光；行业建议做印刷用哑光，因为表面适合上字上图。珠光气球：反光度强、在光下发亮、有光泽层。两者在中文布置圈的口碑是「哑光=有质感/高级/不反光」「珠光=闪亮/适合晚会舞会增加气氛」。对渲染的含义：哑光≈纯 Lambert + 极弱宽 sheen + 轻微表面粗糙度噪点；珠光=哑光的底 + 一层宽柔高光 + 微弱随角色偏。两者底色饱和度都低于标准球，但成因不同（哑光是表面粗糙散射，珠光是半透明片稀释）。",
            "cause": "哑光靠表面微观粗糙化产生漫反射；珠光靠亚表面的片状颗粒产生方向性柔反射。粗糙度作用在表面，珠光作用在表面之下——所以哑光会把高光整个抹掉，珠光只是把高光摊开。",
            "source": "https://zhidao.baidu.com/question/1453047606568642940.html（哑光和珠光的利彩气球区别）；https://zhuanlan.zhihu.com/p/61178288 与 https://www.jiehun.com.cn/baike/article18610/（哑光有质感、拍照不反光、双层更饱和，经 WebSearch 摘要）；https://www.sohu.com/a/544872075_160288（亚光/哑光/亮光的定义辨析）"
          }
        ],
        "terms": [
          "珠光气球",
          "珠光球",
          "珠光乳胶气球",
          "珠光色（气球色系名）",
          "珍珠光气球（罕见，几乎无商业用例）",
          "金属色气球 / 金属气球",
          "金属乳胶气球",
          "铬金属色 / 铬金属气球 / 铬色气球（「铬光气球」不是通行词）",
          "镜面气球",
          "电镀气球 / 镀光气球",
          "亮光气球（非独立品类，只是光泽度形容词）",
          "亚光气球 / 哑光气球",
          "水晶气球 / 透明气球（水晶色）",
          "标准色球 / 普通球",
          "马卡龙气球（马卡龙色，较标准色更浅）",
          "荧光球 / 霓虹球",
          "玛瑙气球 / 大理石气球（中文资料极少）",
          "pearl balloon / pearlized balloon",
          "metallic balloon",
          "chrome balloon / reflex",
          "jewel tone / crystal",
          "fashion / standard",
          "satin",
          "matte balloon",
          "珠光粉 / 珠光颜料（pearlescent pigment）",
          "水性铝银浆（铝粉，做金属/铬效果用）",
          "随角异色（goniochromatism）",
          "彩虹干扰色 / 变色龙珠光粉"
        ],
        "notes": "三件值得注意的事。\n\n一、中文气球圈对「珠光气球」的描述极度同质化：几乎所有中文页面（新浪博客、搜狐、知乎转载、婚礼站）都在复述同一段话——「珠光球表面附有一层珠光粉，在灯光或阳光下反光度比普通球强，看起来会比普通球亮一些；普通球在色彩上比珠光球鲜艳」。这段话回答不了高光形状、色相漂移、不透明度这些渲染真正需要的问题。我因此走了两条补充路径：(1) 中文珠光颜料/珠光粉行业资料（云母+金属氧化物、薄膜干涉、平行排列、随角异色、遮盖力弱），这些是珠光气球外观的直接成因；(2) 国际气球行业的 finish 五分类（Fashion/Jewel/Pearl/Metallic/Chrome），用来确认「珠光=不透明」这个中文资料没明说的关键点。两条路径互相印证，结论一致。\n\n二、最有价值的单一中文来源是一本出版书：《派对与节庆场景制作基础实战：气球篇》第2章（https://m.imarket.qq.com/read/1038493653/7）。它是唯一把 珠光色／马卡龙色／金属色／铬金属色 并列定义、而且用「有些许透明」「完全不透明」来区分金属与铬的中文材料。建议把它当成四材质命名与参数分档的主要依据。该书同章没有覆盖 亚光/哑光 和 玛瑙。\n\n三、搜不到的东西，需求方那边可能要确认：\n- 「铬光气球」查无中文商业用例，工厂叫「铬金属」，零售端常笼统叫「金属气球」。需求方用的「铬光」大概率是从英文 chrome 回译的。\n- 「彩云气球」完全搜不到中文来源，零结果。需求方把它描述成「多色玛瑙」这条线索目前没有任何外部材料支撑，只能按需求方定义做。\n- 「玛瑙气球」中文资料也极少（搜索基本被玉石玛瑙淹没），如果后续要调研这一档，建议改用「大理石气球」「marble balloon」「agate balloon」作为检索词，命中率会高很多。\n- 另有两个页面抓不到：zhuanlan.zhihu.com 与 baike.baidu.com 返回 403，nmcolor.com 与 ch2222.com 连接超时。这几个站的内容我通过 WebSearch 摘要与新浪博客同文转载做了替代覆盖。"
      },
      {
        "findings": [
          {
            "topic": "「哑光」＝「亚光」，是同一个词的两种写法，不是两种气球",
            "appearance": "非亮光面。表面「有点发毛，像磨砂玻璃的表面那样」。反光率低，光线模糊不明显，光向四周各个方向发射，光感柔和、不刺眼。与「亮光／高光」相对。",
            "cause": "汉语词汇的异写，行业内两种写法混用（电商标题里 哑光气球／亚光气球 指同一种货）。光学上指低镜面反射率、以漫反射为主的表面。",
            "source": "https://baike.baidu.com/item/%E5%93%91%E5%85%89/4931881（百度百科「哑光」，正文经搜索摘要获得，页面本身 403）；https://www.sohu.com/a/544872075_160288（究竟是「亚光」还是「哑光」）；https://www.zhihu.com/question/420014668"
          },
          {
            "topic": "哑光气球的不透明度：是真的完全不透光",
            "appearance": "厂商规格直接标注 Opaque (Not see through)。中文侧的说法是马卡龙／哑光气球「吹起之后不会有廉价的透明感」。对照组：水晶球／透明球是 semi-transparent，allow light to pass through, creating a soft glow；而劣质薄球充气后会变透明。",
            "cause": "色料（含钛白粉一类白色颜料，遮盖力强）+ 消光粉体填料的高添加量，加上球皮本身做得厚（电商普遍标 1.2g／1.3g 加厚），使透射光几乎归零。渲染上应当按「无次表面透射、纯反射体」处理，与现有水晶／透明乳胶观感是两条路。",
            "source": "https://www.allamericanballoons.net/products/11-sempertex-pastel-matte-pink-latex-balloons-100-count（Sempertex Pastel Matte 规格：Opaque (Not see through)）；https://www.cvlinens.com/blogs/product-101/balloon-decor-basics-everything-you-need-to-know-about-latex-balloons（Crystal 为对照）；https://zhuanlan.zhihu.com/p/47691566（马卡龙色气球「不会有廉价的透明感」，搜索摘要）"
          },
          {
            "topic": "哑光气球的高光：不是没有，而是「大而散、无眩光」",
            "appearance": "英文厂商原话是 a frosted finish with no noticeable glare —— 没有刺眼的反光点，但整体有一层 velvet sheen（天鹅绒般的微光）。中文的哑光定义同样是「由于是漫反射，视觉效果柔和，不会刺激眼睛」。明确的对照：珠光球「在灯光或阳光下反光度比普通球强，看起来会比普通球亮一些」。",
            "cause": "表面微观凹凸把入射光打散成漫反射，镜面波瓣被拉得极宽。所以渲染上不该给一个锐利的小高光点，而是给一个覆盖大半个球面的、边缘几乎看不出界限的低强度亮区（高 roughness、低 specular 强度），亮度远低于现有水晶乳胶。",
            "source": "https://www.borunballoon.com/news/matte-vs-glossy-latex-balloons.html（雄县 Borun 乳胶制品厂：matte 为 frosted finish with no noticeable glare）；https://zhuanlan.zhihu.com/p/477565234（哑光漆漫反射、视觉柔和）；https://www.sohu.com/a/366750167_120021260（普通球 vs 珠光球反光度对比）"
          },
          {
            "topic": "表面颗粒感：视觉上有「粉笔／磨砂」感，手感反而比亮面球更细更软",
            "appearance": "厂商对 Pastel Matte 的形容是 soft, chalky finish（柔和的粉笔感）和 muted and velvety appearance。但触感描述是反的：「The surface of matte latex balloons is finer and softer」，而亮面球才是 smoother surface with a distinct, translucent latex feel。",
            "cause": "消光是靠微米级粉体在成膜时顶出微起伏，尺度远小于肉眼可分辨，所以人眼读到的是「一层雾／粉」而不是可数的颗粒。渲染时应做成极细的高频法线扰动或直接用高 roughness，绝不要做成可见的颗粒纹理或噪点斑块——那会立刻变成「脏」而不是「哑光」。",
            "source": "https://www.borunballoon.com/news/matte-vs-glossy-latex-balloons.html；https://www.allamericanballoons.net/products/5-sempertex-pastel-matte-assortment-latex-balloons-100-count（soft, chalky finish）；https://www.instaballoons.com/collections/pastel-matte"
          },
          {
            "topic": "哑光是怎么做出来的（物理消光原理）",
            "appearance": "成品表面呈均匀无光泽的雾面，没有涂层特有的色偏或彩虹效应。",
            "cause": "「消光可以分为物理消光和化学消光，其中物理消光通过加入消光剂（粉体颗粒）使其在成膜过程中形成凹凸不平的表面，增大对光的散射，减少光的反射，从而达到哑光的效果。」乳胶气球是浸渍法成型（模具浸凝固剂→浸胶乳→成膜→干燥硫化），消光剂随胶乳一起沉积在球皮里。注意方向相反的一条：亮面／珠光球是**额外加**珠光粉／金属粉涂层（an additional pearlescent coating process、metallic powder），所以哑光不是「少了一层」，而是「多了一种粉」。",
            "source": "https://zhuanlan.zhihu.com/p/533382746（水性哑光树脂的消光原理，搜索摘要）；https://baike.baidu.com/item/%E8%83%B6%E4%B9%B3/8407859（胶乳浸渍法工艺）；https://www.borunballoon.com/news/matte-vs-glossy-latex-balloons.html"
          },
          {
            "topic": "意外发现：真实乳胶气球会自己变哑光（氧化起雾），这是最常见的哑光来源",
            "appearance": "「气球充气后暴露在空气中，降解就开始了……气球充气后不久，表面就起了一层雾。高温和阳光会加快这个过程。」英文侧描述同样是 lose their shine, and instead gain a velvet sheen，称作 oxidation。",
            "cause": "天然乳胶暴露在氧气／紫外下表面降解，生成微裂纹与粉化层，把原本的镜面反射打散。对模拟器有直接价值：同一只球「刚吹起来」和「放了两小时」的观感本来就不同，哑光完全可以做成一个随时间推进的参数，而不只是一个静态材质档位。",
            "source": "https://blog.sina.com.cn/s/blog_823c8e280101dhca.html（你不可不知的气球常识：表面起雾）；https://www.aloballoons.com/Why-do-balloons-turn-matte-id64270507.html；https://www.rockinrobotparty.com/blog/matteballoons"
          },
          {
            "topic": "关键区分：「哑光」和「马卡龙」不是一回事，是两条正交的轴",
            "appearance": "哑光＝质感轴（表面光泽度）；马卡龙＝色相轴（低饱和色系）。四种组合在市场上都真实存在：哑光马卡龙、珠光马卡龙、哑光纯色、亮面马卡龙。有厂家标题直接写「5寸哑光珠光马卡龙乳胶气球」，把三个词并列当三条产品线。",
            "cause": "两个词来自不同维度：一个说的是反光方式，一个说的是颜色配方。厂家分类页把「哑光气球 / Matte、马卡龙粉彩气球 / Macaron Pastel、珠光气球 / Pearl、金属气球 / Chrome Metallic、复古气球 / Retro」并列成平级子类，说明业内也是这么切的。对实现的含义：材质档位（哑光）和调色板（马卡龙）应当拆成两个独立参数，不要把「哑光」硬编码成一组粉色。",
            "source": "https://balloonsuppliercn.com/zh/product-category/latex-balloons/（迎希气球分类页：哑光／马卡龙／珠光／金属／复古并列）；https://www.chinagoods.com/store/goodsdetail/1963794967472726017（「哑光珠光马卡龙」三线并列的批发标题）；https://zhuanlan.zhihu.com/p/370344642"
          },
          {
            "topic": "马卡龙色的可量化定义：纯色加 10%~30% 灰，同时提亮",
            "appearance": "高明度、低饱和、低对比，核心观感是「粉色滤镜」——看起来总是「粉粉的」：粉红、粉蓝、粉紫、粉绿、粉棕。不是单一颜色而是一整套配色系统。",
            "cause": "「在纯色的基础上，加入10%-30%的灰度，就得到了马卡龙色」，并且「在加入灰调的同时还调亮了色调」。落到 HSV 上大致是：H 保持，S 降到 30%~55%，V 抬到 85%~95%。这正是你要的「偏粉白／降饱和」的数值化说法。",
            "source": "https://zhuanlan.zhihu.com/p/370344642（什么是马卡龙色）；https://www.color5.com/color_system/macaron/；https://www.163.com/dy/article/FQ9L5UIA0537A71P.html"
          },
          {
            "topic": "莫兰迪色 vs 马卡龙色：都降饱和，但明度走向相反",
            "appearance": "莫兰迪是「灰色滤镜」，看起来「灰灰的」——去饱和、加灰、低明度，恬淡宁静。马卡龙是「粉色滤镜」，看起来「粉粉的」——加灰的同时把明度顶上去。",
            "cause": "莫兰迪在纯色里掺灰并压暗（加灰又加黑），马卡龙掺灰的同时加白提亮。所以如果需求方说「莫兰迪色哑光球」和「马卡龙哑光球」，两者的球面基色明度差可达 20~30%，不能共用一套调色逻辑。",
            "source": "https://zhuanlan.zhihu.com/p/79928647（莫兰迪灰）；https://zhuanlan.zhihu.com/p/59577036（莫兰迪色 or 马卡龙色）；https://www.163.com/dy/article/IMSM0GUT0514BQ68.html（美拉德、马卡龙、莫兰迪译名趣谈）"
          },
          {
            "topic": "糖果色 ≠ 马卡龙色，糖果色气球通常不是哑光观感",
            "appearance": "糖果色是高饱和 + 高明度的明艳色（薄荷绿、柠檬黄、草莓红等），「每个颜色都有强烈的存在感」，「明度值普遍高于常规色彩40%以上」。给人梦幻刺激感，和马卡龙的柔和内敛是两回事。",
            "cause": "糖果色只加白提亮不怎么降饱和，马卡龙加灰降饱和。市场上「糖果色气球」这个说法常被当成马卡龙的近义词乱用，但严格讲它对应的是高饱和亮面球（更接近传统标准色球），做哑光材质时不应该套用糖果色板。",
            "source": "https://baike.baidu.com/item/%E7%B3%96%E6%9E%9C%E8%89%B2/3040448（糖果色，搜索摘要）；https://zhuanlan.zhihu.com/p/75497836（高级灰 VS 糖果色）；https://zhuanlan.zhihu.com/p/370344642"
          },
          {
            "topic": "奶油色气球：低饱和高明度的米白／驼色系，天然绑定哑光材质",
            "appearance": "「奶油色是介于白色和米黄色之间的一种饱和度低的驼色系」，高明度、低饱和。配套推荐的材质是「哑光或柔光的材质，珍珠白、米灰色、奶油白这类视觉简约干净」。英文侧对应 cream balloons，色域从 soft beige 到 ivory。",
            "cause": "奶油风审美本身就排斥亮面反光（亮面会显廉价），所以「奶油色」在中文气球语境里几乎默认是哑光的，这也是为什么「奶油色气球」和「哑光气球」在电商里常常互为搜索词。对实现：奶油色可以直接做成哑光材质的一个预设色，而不是独立材质。",
            "source": "https://www.163.com/dy/article/HC0TH6US055219AT.html（奶油风4点）；https://m.163.com/dy/article/K8KBINP20556BCJC.html（奶油风7个基因：亮面 vs 哑光）；https://www.etsy.com/market/cream_balloons"
          },
          {
            "topic": "重要背景：传统气球行业分类里根本没有「哑光」这一档",
            "appearance": "老派分类是「乳胶气球从色泽上分为标准色、珠光色、水晶色、荧光色四大类」，常用的只分普通球和珠光球两种。「哑光」「马卡龙」「莫兰迪」「奶油」「复古」全是近十年电商／派对布置圈新造的品类名。",
            "cause": "这正好印证了任务前提——这些是中文市场的品类名，英文侧没有一一对应的老词。英文最接近的官方产品线名是 Sempertex/Betallatex 的 Pastel Matte，以及泛用的 matte balloons；Qualatex 体系里并没有对等的 matte 线（它的 Fashion 系是标准亮面）。所以做需求对齐时不要指望能找到英文权威定义，应以中文电商实拍观感为准。",
            "source": "https://www.sohu.com/a/366750167_120021260（标准色／珠光色／水晶色／荧光色四大类）；https://www.hunliji.com/bai_ke/detail_20573；https://www.instaballoons.com/collections/pastel-matte（Pastel Matte 产品线）"
          },
          {
            "topic": "次要但对渲染有用：哑光球不留指纹、脏污不明显",
            "appearance": "Matte balloons are less likely to attract fingerprints and smudges compared to their glossy counterparts。中文侧对应的通用说法是「哑光更耐脏」。",
            "cause": "漫反射表面不会像镜面那样把油脂残留处的反射差异放大。对模拟器的含义：不需要给哑光材质加指纹／污渍图层，反而应当比水晶材质更「干净均匀」。",
            "source": "https://chaoee.com/matte-balloons-a-modern-twist-to-classic-decorations/（搜索摘要，页面 403）；https://zhuanlan.zhihu.com/p/477565234（哑光更耐脏）"
          }
        ],
        "terms": [
          "哑光气球",
          "亚光气球（同义异写，非另一品类）",
          "雾面气球",
          "磨砂气球",
          "马卡龙气球 / 马卡龙色气球",
          "马卡龙粉彩气球",
          "奶油色气球",
          "奶油风气球",
          "糖果色气球",
          "莫兰迪色气球 / 高级灰气球",
          "复古色气球 / 复古暮光系列",
          "珠光气球（对照组）",
          "标准色球 / 普通球（对照组）",
          "水晶色球 / 透明气球（对照组）",
          "金属球 / 铬色球（对照组）",
          "荧光球（对照组）",
          "消光剂 / 物理消光",
          "钛白粉（遮盖力色料）",
          "matte balloon",
          "Pastel Matte（Sempertex / Betallatex 官方产品线名，最接近「哑光气球」的英文对应）",
          "macaron balloon / macaron pastel balloon",
          "candy color balloon",
          "cream balloon",
          "Morandi color",
          "retro / vintage latex balloon",
          "frosted finish",
          "chalky finish",
          "velvety / velvet sheen",
          "muted color",
          "no noticeable glare",
          "opaque (not see through)",
          "crystal / translucent balloon（对照组）",
          "pearlized / pearl finish（对照组）",
          "chrome metallic（对照组）",
          "matting agent（消光剂）",
          "oxidation（氧化起雾，天然哑光化）"
        ],
        "notes": "【抓取障碍】知乎（zhihu.com / zhuanlan.zhihu.com）、百度百科、抖音、小红书全部对 WebFetch 返回 403 或是纯 JS 壳，正文只能通过搜索引擎的摘要片段拿到，无法逐字核对全文。凡标注「搜索摘要」的 finding，引文准确度略低于直接 fetch 到的英文厂商页。sohu.com、balloonsuppliercn.com、allamericanballoons.net、borunballoon.com、cvlinens.com 可以正常 fetch。另有若干页超时（m.sto.net.cn 乳胶配方页、balloons.fandom.com 的 Balloon Finishes 分类页、cjzcc.com 的哑光/磨砂/雾面/消光对比页），值得后续重试，尤其 fandom 那页可能有最完整的 finish 分类表。\n\n【意外发现 1｜最有价值】乳胶气球会自己变哑光。「气球充气后不久，表面就起了一层雾」，英文叫 oxidation，高温和阳光加速。也就是说哑光在真实气球上不只是一个出厂材质，还是一个时间函数——BalloonSpace 完全可以把「哑光度」做成随充气时长缓慢上升的量，这比四个静态档位更贴近「真实乳胶贴在桌面上」的目标。\n\n【意外发现 2】存在「透明哑光气球」这种 SKU（迎希气球的哑光分类下有透明色）。说明在业内认知里，哑光是叠加在任意基底上的独立质感轴，可以叠在透明乳胶上得到 frosted glass 一样的观感。这对实现是个好消息：哑光可以做成一个 shading 修饰器而不是一整套新材质，直接作用在现有水晶乳胶之上。\n\n【意外发现 3】哑光和亮光的成因方向和直觉相反。亮面／珠光球是**额外加**了珠光粉或金属粉涂层，哑光球才是「基础款 + 消光粉」。不要把哑光实现成「把现有水晶材质的高光调低」，那在物理上是拿掉涂层；正确的心智模型是往球皮里掺入散射粉体，结果是高 roughness + 高不透明度 + 基色被粉体抬亮（偏粉白正是粉体带来的）。\n\n【没搜到的东西】1）中文侧完全没有对哑光气球「颗粒感」的直接描述，颗粒尺度只能从消光剂原理反推，建议实现时按「肉眼不可分辨、只呈现为一层雾」处理。2）没有任何来源给出哑光气球的光泽度数值（GU / gloss unit），无法给 roughness 一个有依据的具体值。3）没查证「哑光球是否真的比普通球厚」——电商标题里哑光几乎总和「加厚 1.2g／1.3g」绑定，但这更可能是营销话术而非工艺必然，如果球皮厚度会影响你的物理模拟，这条不要当事实用。4）「彩云」在本轮检索里完全没有出现在任何气球品类语境中，只有「复古暮光（retro twilight）」系列在色名上略有渐变意味，供另一路调研参考。"
      },
      {
        "terms": [
          "玛瑙气球（最主流叫法）",
          "玛瑙纹气球",
          "云彩气球 / 云彩乳胶气球",
          "彩云气球 / 彩云玛瑙气球 / 玛瑙彩云气球",
          "大理石纹气球 / 大理石气球",
          "单色玛瑙气球（1688 用来区分「一色+白」那一档）",
          "彩虹玛瑙气球",
          "渐变色气球（婚礼纪百科对「彩云气球」的别称）",
          "艺术气球（1688 标题里的泛称）",
          "油漆气球 / 云彩印花气球（1688 标题里带出的工艺词）",
          "双层玛瑙气球（强调外面那层透明胶皮）",
          "加厚玛瑙气球（2.2g / 2.8g / 3.3g / 3.4g / 3.5g 档）",
          "agate balloon / agate print balloon",
          "marble balloon / marbled balloon / marble swirl balloon",
          "SuperAgate / Super Agate（Qualatex、Cattex 的型号名）",
          "Rainbow Agate（多色款的英文型号名）",
          "tie dye balloon / swirl balloon（英文电商标题里的同义写法）",
          "double-stuffed balloon / double stuffing（套球，是另一回事，别和玛瑙混）"
        ],
        "findings": [
          {
            "topic": "「玛瑙气球」的中文行业定义",
            "appearance": "球皮表面有不规则纹路，酷似玛瑙和大理石；每一只球的纹路都不一样；外面还包一层透明的膜，所以比普通球贵；打气膨胀过程中纹路展开，观感更「高端」。另一条婚礼纪百科的说法：「把彩色气球印制成有玛瑙纹路的气球，它具有玻璃质感和鲜艳的色彩，一般在外面都会包裹一层透明气球」。",
            "cause": "两条独立中文来源都强调两件事：(1) 纹路随机、每只唯一；(2) 外层有一层透明胶皮。这直接对应「彩色纹路层 + 外罩透明光泽层」的双层球皮结构，是渲染时最该照抄的结构。",
            "source": "https://ishare.ifeng.com/c/s/7qnHF1qY6hI（凤凰网「气球布置很简单丨气球装饰」）；同段文字亦见 https://www.douban.com/note/738226615/ ；婚礼纪百科说法经 hunliji.com 站内检索得到（具体页面被反爬挡住，未能直抓正文）"
          },
          {
            "topic": "纹路形态：宽条带 + 细丝混排，不是纯漩涡",
            "appearance": "实拍图看：以「宽带」为骨架——单条白带能占到球面宽度的 8%~25%，一只球上通常 4~8 条主带；主带旁边伴生一批发丝级的细纹（1~3 px 级），像木纹的年轮线。整体是「流动的带状」而不是同心圆漩涡：带子沿着球面走一条长长的、微微起伏的曲线，偶尔在某处打个弯或分叉，但不会绕成一个封闭的涡心。黑色款对比最极端，几乎是宽黑带 + 宽白带的分块。",
            "cause": "来自在售 1688/义乌商品实拍图的直接观察（蓝白、黄白、绿白、粉白、紫白、黑白多组）。这种「宽带夹细丝」的分布是液态胶在提拉时被拉伸剪切出来的典型形态，不是印章式图案。",
            "source": "https://cn.bing.com/images/search?q=%E7%8E%9B%E7%91%99%E6%B0%94%E7%90%83 的 1688 商品实拍图，例：https://tse2-mm.cn.bing.net/th/id/OIP-C.b1pc22q9D3z-Sb0mQTv35wHaFj （保定白沟瑄航乳胶，六色单色玛瑙合影）、https://tse2-mm.cn.bing.net/th/id/OIP-C.Zg6YxzrgVSsKA4uPJsQWbgHaHa （蓝白玛瑙）"
          },
          {
            "topic": "纹路走向：沿经线（球嘴→球顶），在球嘴处收敛",
            "appearance": "条带整体是「经线方向」的：从球嘴那一端出发，向上散开，在赤道附近最宽，到球顶再收拢或消失。所有带子在球嘴附近挤成一束、几乎汇聚到一点，越往赤道越张开。这是玛瑙气球最好认的特征，也是最容易做错的地方——横向环带（像土星环）是错的。",
            "cause": "符合「模具从胶槽里竖直提拉」的工艺：模具倒插进胶液再垂直拔出，漂在液面的异色胶被沿着提拉方向拖成条纹，所以条纹天然平行于提拉轴，在模具尖端（成品即球嘴）收敛。",
            "source": "同上组 1688 实拍图；工艺侧佐证见 https://support.bargainballoons.com/support/solutions/articles/27000056353-qualatex-superagate-latex-balloons"
          },
          {
            "topic": "边界：全部是晕开的，没有锐边",
            "appearance": "色与色之间没有一条硬边。宽带中心最饱和，往两侧在大约 2~6 个像素带宽内渐变到底色，像水彩在湿纸上洇开。细丝是例外：细丝本身很细、对比较强，但仍带一圈淡淡的羽化。整只球上找不到一条矢量式的硬边界。",
            "cause": "两种液态乳胶在未固化时互相接触、界面被剪切拉薄并轻微互溶，所以是扩散边界。渲染时用 smoothstep 的过渡带宽必须明显大于 0，不能用 step。",
            "source": "1688 商品实拍图（同上），尤其 https://tse2-mm.cn.bing.net/th/id/OIP-C.kvkWqc5uR2CqKGzkui022gHaHa （黑白、蓝白特写）"
          },
          {
            "topic": "颜色数量：单色玛瑙 = 一个饱和主色 + 白；这是绝对主力",
            "appearance": "在售的单色玛瑙就是「主色 + 白」两色，白色永远在场：蓝+白、黄+白、绿+白、粉+白、紫+白、黑+白、红+白。不是同色系深浅（不是深蓝配浅蓝），而是彩色配白。主色通常相当饱和，接近标准色而不是马卡龙色。苏宁在售款的颜色选项就直接叫「玛瑙气球粉色/紫色/黑色/黄色/蓝色/绿色」。",
            "cause": "工艺上第二种胶就是白胶（或本色胶），所以白是结构性的、不是设计选择。英文市场的型号名把这一档叫 Super Agate，命名形如「Red & White Super Agate」，同样是「一色 + 白」。",
            "source": "https://product.suning.com/0071342580/12324800569.html ；https://www.balloonsdirect.com/latex-balloons/stock-design-printed-latex-balloons/marble-agate-latex-balloons ；1688 标题「10寸玛瑙单色彩色气球」「跨境热卖12英寸单色玛瑙气球云彩大理石乳胶气球」"
          },
          {
            "topic": "「彩云」= 多色玛瑙，这个等式在商品命名里是明写的",
            "appearance": "一只彩云球上同时出现 3~6 个互相对比的色相（粉红 / 藏蓝 / 明黄 / 白，或 粉 / 蓝 / 黄 / 绿 / 紫），仍然是经线方向的宽带，仍然在球嘴收敛，仍然混白。是对比色并置，不是同色系渐变。婚礼纪把它叫「渐变色气球」，说「气球表面的颜色呈现的都是随机模式，每一个气球都是独一无二的」。",
            "cause": "同一套提拉工艺，只是胶槽液面上漂的是多种颜色而不是一种。商品标题直接把三个词串在一起用：「12寸彩云大理石纹玛瑙乳胶气球渐变色气球」「10寸玛瑙彩色乳胶气球…云彩大理石乳胶气球」「10寸加厚玛瑙彩云气球 云彩乳胶气球」——玛瑙 / 云彩 / 彩云 / 大理石在中文市场是同一品类的不同叫法，彩云特指多色那一档。",
            "source": "https://www.chinagoods.com/store/goodsdetail/1787015353128869889/ ；https://cn.bing.com/images/search?q=%E7%8E%9B%E7%91%99%E6%B0%94%E7%90%83%20%E4%BA%91%E5%BD%A9 的标题集合；英文对应型号 Rainbow Agate（Pink/Violet、Red/Orange）见 https://www.balloonsdirect.com/latex-balloons/stock-design-printed-latex-balloons/marble-agate-latex-balloons"
          },
          {
            "topic": "工艺：模具二次浸胶，不是往球里泼颜料、也不是小球套大球",
            "appearance": "成品看起来像「颜料在球皮里流动」，因为颜料确实在球皮里。",
            "cause": "行业说明写得很直白：「These balloon molds are dipped twice to create unique patterns of swirls and lines」「Each pattern is unique to the dipping process」。也就是模具先后浸两次（或浸入漂着异色胶的胶槽），两层液态胶在提拉时互相拖曳、剪切，形成条纹后一起硫化成一张球皮。术语表把这一品类定义为「A latex balloon featuring a marbled, stone-like pattern that mimics the mineral agate」。注意：真的「小球套大球」在行业里是另一个词 double-stuffed / 套球（「One inflated latex balloon inserted inside another」），跟玛瑙不是一回事，别搞混。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000056353-qualatex-superagate-latex-balloons ；https://www.balloonconcierge.com/Balloon-Glossary"
          },
          {
            "topic": "「外面包一层透明膜」= 第二层透明胶皮，不是塑料袋，也不是另一只球",
            "appearance": "纹路看上去不在最外表面，而是沉在一层薄薄的透明胶皮底下：高光打在最外层，纹路在高光下面被照亮但不被高光「切断」，边缘处纹路会被这层皮轻微折射得更柔。",
            "cause": "两条中文来源分别说「外面会包一层透明的膜」和「外面都会包裹一层透明气球」，1688 标题里也直接有「好时代双层玛瑙气球」这种写法。对渲染的含义：材质应建成两层——底下一层是彩色纹路层（参与厚度/密度变化），上面一层是无色透明乳胶（只贡献高光与轻微折射）。",
            "source": "https://ishare.ifeng.com/c/s/7qnHF1qY6hI ；婚礼纪百科（hunliji.com 站内检索摘要）；1688 标题「好时代双层玛瑙气球10寸12寸」，见 https://cn.bing.com/images/search?q=%E7%8E%9B%E7%91%99%E6%B0%94%E7%90%83"
          },
          {
            "topic": "纹路在球皮里 → 随拉伸一起变形，而且会「变淡」而不是「变密」",
            "appearance": "充气时纹路跟着球面一起铺开：条带变宽、细丝被拉细拉长、整体图案从球嘴向赤道扇形张开；同时颜色变淡、透光变强（单位面积上的色素变少，跟球皮变薄同步）。中文描述也写「在给玛瑙气球打气的过程中，气球不断膨胀，独特的纹路给人一种更高端的感觉」。",
            "cause": "色素是和乳胶一起硫化进球皮的，不是贴在表面、更不是浮在球腔里，所以它的形变就是球皮的形变。对 BalloonSpace 的直接含义：纹路应当定义在**材料坐标系（未变形的参考构型）**上，由网格顶点的初始 UV 采样，再随顶点位移被动拉伸；同时纹路的不透明度/饱和度应随局部面积拉伸比 λ 下降（同一套控制球皮厚度的量），这样一只吹到极限的玛瑙球会自然地变成淡色宽带，而不是保持原样。",
            "source": "https://ishare.ifeng.com/c/s/7qnHF1qY6hI ；工艺依据见 Qualatex SuperAgate 说明（二次浸胶，色素在胶皮内）"
          },
          {
            "topic": "每只唯一、不可重复，这是卖点也是观感要求",
            "appearance": "同一包 10 只里找不到两只纹路相同的；连主带条数都不一样。",
            "cause": "浸胶是流体过程，随机性来自液面上胶的瞬时分布，不可复制。多个来源都把「no two balloons are alike」当卖点写。渲染上意味着：纹路必须由每只球独立的随机种子驱动（条带数量、相位、宽度、弯曲度都要抖动），不能是一张贴图铺所有球。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000056353-qualatex-superagate-latex-balloons ；婚礼纪百科对彩云球「每一个气球都是独一无二的」；https://ishare.ifeng.com/c/s/7qnHF1qY6hI"
          },
          {
            "topic": "光泽：是高光泽「玻璃质感」，不是哑光",
            "appearance": "实拍图上高光是又亮又收拢的一小块（典型乳胶水晶/标准球的窄高光），亮到能把底下的纹路直接洗白。婚礼纪的说法是「具有玻璃质感和鲜艳的色彩」。",
            "cause": "外面那层透明胶皮贡献了额外的镜面反射。所以玛瑙材质的 BRDF 应该更接近现有的「水晶/透明乳胶」那一档（窄 lobe、高强度高光），而不是哑光档——四种材质里，玛瑙的高光参数应该复用水晶那套，只在 albedo 层换成纹路。",
            "source": "婚礼纪百科（hunliji.com 站内检索摘要）；1688 实拍图 https://tse2-mm.cn.bing.net/th/id/OIP-C.kvkWqc5uR2CqKGzkui022gHaHa 、https://tse4-mm.cn.bing.net/th/id/OIP-C.bgs8eyf2epxnD8YBeWMjugHaHa"
          },
          {
            "topic": "规格：偏厚，10寸/12寸为主，2.2~3.5 克",
            "appearance": "和普通 1.8g 球比更厚实、更不透光，未充气时颜色很深。",
            "cause": "多出一层胶皮必然更重，所以在售的几乎全是「加厚」款：1688 标题里 2.2g、2.3g、2.8g、3.3g、3.4g、3.5g 都有，尺寸集中在 10 寸和 12 寸；中国工厂的英文页也写 12inch 2.8g、High quality Nature Latex。厚 → 同样气压下拉伸比更小 → 纹路被拉开的程度比普通球温和，这点如果要做物理耦合可以纳入。",
            "source": "https://partyballoonfactory.en.made-in-china.com/product/QGApJUDlmLWs/China-Latex-Balloon-Multicolor-Marbled-Agate-Ballons-Rainbow-Color-Marble-Balloon.html ；1688 标题集合见 https://cn.bing.com/images/search?q=%E7%8E%9B%E7%91%99%E6%B0%94%E7%90%83%20%E4%BA%91%E5%BD%A9"
          },
          {
            "topic": "「扎染」是这个品类的英文市场同义词，中文市场基本不用",
            "appearance": "同样的球，英文标题会写成「Color Marble Tie Dye Swirl Effect Balloons」「Rainbow Tie Dye Balloons … Agate Marble Latex Swirl Balloons」「tie-died natural latex」，视觉指向和玛瑙完全一致：swirl（流动条带）+ marble（大理石）+ tie dye（扎染晕色）。",
            "cause": "英文没有对应「玛瑙气球」的现成词，卖家就并列堆同义词。反过来中文搜「扎染气球」几乎搜不到气球商品，只搜到布艺扎染——说明中文市场统一收敛到了「玛瑙 / 云彩 / 彩云 / 大理石」这四个词。tie dye 这个词对我们的用处是：它提示纹路的观感应该有「晕染」而非「印刷」的质地。",
            "source": "https://www.amazon.com/Rainbow-Balloons-Decoration-Wedding-Birthday/dp/B07PBJVSLP（标题）；https://topsmalibu.com/products/12-marble-balloons（「tie-died natural latex」「playful swirls of classic marbles」）"
          },
          {
            "topic": "1688 标题里出现的「印刷 / 印花 / 油漆」是商家话术，别当成真工艺",
            "appearance": "标题如「12寸3.4克玛瑙球 印刷 云彩 特色油漆气球 圆形玻璃婚庆喜庆用品」「新款玛瑙乳胶气球 10寸加厚圆形云彩印花气球」。",
            "cause": "中文卖家把「表面有花色」一律写成印刷/印花/油漆以便被搜到，苏宁的规格参数栏也把「图案」填成「印花」。但实拍纹路在球嘴收敛、边界晕开、每只不同，这三条都不是印刷能做出来的，和二次浸胶的说法一致。提醒：不要因为看到「印刷」两个字就把玛瑙做成「贴一张固定贴图」，那会丢掉随拉伸变形和每只唯一这两个关键观感。",
            "source": "https://cn.bing.com/images/search?q=%E7%8E%9B%E7%91%99%E6%B0%94%E7%90%83%20%E4%BA%91%E5%BD%A9 的 1688 标题；https://product.suning.com/0071342580/12324800569.html （图案：印花）"
          }
        ],
        "notes": "搜到的意外发现：\n\n1. 中文市场里「玛瑙 / 云彩 / 彩云 / 大理石纹」是同一个品类的四个叫法，在 1688 标题里经常四个词串在一条标题上（「12寸彩云大理石纹玛瑙乳胶气球渐变色气球」）。需求方说的「彩云=多色玛瑙」是对的，而且 1688 自己有「单色玛瑙气球」这个 SKU 名来跟多色款对着卖——这个二分法可以直接照搬成两个材质预设（或一个材质 + 色数参数）。\n\n2. 婚礼纪把「彩云气球」又叫「渐变色气球」。这是个坑：它说的「渐变」指颜色随机过渡，不是我们理解的 gradient/ombre 球。真正的 ombre 球（一只球上从深到浅的单向渐变）在中文里叫「渐变球」，和彩云不是一回事，做设置项命名时要避开。\n\n3. 最关键的工艺结论（二次浸胶 + 外层透明胶皮）在中文网页上只有消费者层面的模糊描述（「外面包一层透明的膜」），行业层面的确切说法来自英文来源（Qualatex SuperAgate「dipped twice」）。两边能对上，但如果需求方要中文出处，只能给到凤凰网/婚礼纪那种口语描述。\n\n4. 「泼墨气球」作为气球品类基本不存在——搜不到任何商品，中文全指水墨画/漆扇。「扎染气球」中文也搜不到气球，只搜到布艺扎染；tie dye 只在英文电商标题里作为玛瑙的同义词出现。这两个词建议不要进 UI 文案。\n\n5. 需要避开的同名坑：(a)「玛瑙亮片气球」是往球里塞亮片的另一种商品，跟纹路无关；(b)「玛瑙粉」是马卡龙系里的一个颜色名（agate pink），不是玛瑙纹；(c)「套球 / double-stuffed」是把一只球塞进另一只球的手法，行业术语明确，不要跟玛瑙的双层胶皮混为一谈。\n\n搜不到的东西：\n- 知乎（zhuanlan.zhihu.com/p/47691566、p/346217790 两篇看标题都非常对口）、小红书、淘宝全部 403 或不可访问，WebFetch 打不开，这几处大概率有更细的气球师视角描述，没能拿到。\n- 中文的气球厂生产工艺文档只找到通用浸渍流程（模型→清洗→浸凝固剂→浸配合胶乳→烫热水→脱模→泡洗→涂隔离剂充气定型→硫化→成品），完全没提花纹球怎么做。没有找到任何中文的「玛瑙球生产线」说明。\n- 没找到未充气 vs 充气的对照图，所以「纹路随充气变淡」这一条是由工艺（色素在胶皮内）+ 中文描述（打气时纹路展开）推出的，不是直接的图像证据。若要坐实，建议去小红书/抖音搜「玛瑙气球 开箱」看未充气实物。\n\n给渲染实现的两句话总结：玛瑙 = 在材料坐标系上定义的、沿经线走向、在球嘴收敛的宽带+细丝混合噪声（边界全部 smoothstep 羽化），主色+白两色（彩云则 3~6 个对比色+白），每只球独立随机种子；上面再罩一层无色高光泽乳胶层。纹路的 alpha/饱和度随局部面积拉伸比衰减，复用现有球皮厚度那套量即可。"
      },
      {
        "findings": [
          {
            "topic": "「彩云气球」确实是中文气球市场里真实存在的品类名（但属于行业营销名，非标准分类）",
            "appearance": "婚礼纪百科对「婚房气球种类」的原文定义：「彩云气球又称渐变色气球，气球表面的颜色呈现的都是随机模式，可以说每一个气球都是独一无二的。」即：一只球上颜色随机分布、没有两只一样。1688／义乌购／淘宝／苏宁上有大量在售 SKU，标题如「12寸彩云气球100个」「10寸彩云玛瑙气球ins网红婚庆生日派对装饰用品大理石纹乳胶气球」「彩云气球 儿童玩具气球 云彩气球 厂家直销12寸3.5克加厚玛瑙气球」。阿里1688「彩云气球」聚合页显示 651 条产品。常见规格为 10寸／12寸，胶重 2.2g／2.8g／3.2g／3.5g 的加厚款——加厚意味着乳胶本体偏不透明、颜色更实，不像水晶球那样透光。",
            "cause": "这是派对／婚庆用品行业自己起的商品名，用来描述「印在球面上的随机多色花纹」，不是任何国标或工艺分类。所以同一只货在不同店铺会被叫成彩云／云彩／玛瑙／彩虹玛瑙／大理石纹，名字随卖家走。",
            "source": "https://www.hunliji.com/bai_ke/detail_8084（婚礼纪「婚房布置气球怎么粘贴」）；商品标题来自 1688.com / yiwugo.com / chinagoods.com / 淘宝，经 www.so.com 与 www.sogou.com 检索页抓取"
          },
          {
            "topic": "关键结论：「彩云」和「玛瑙」在市场上不是两种纹理，而是同一种纹理的「单色版」与「多色版」——需求方说的「彩云＝多色玛瑙」是准确的",
            "appearance": "玛瑙气球按单一颜色分 SKU 卖：紫色玛瑙、粉色玛瑙、蓝色玛瑙、黄色玛瑙、黑色玛瑙，规格写成「10寸紫色玛瑙100个」，即一只球上只有一种彩色颜料在底色上漩涡状铺开（双色关系：底色＋一种花纹色）。而「彩云」对应的是混色款——义乌购同一商品页里并排列着两个规格：「12寸彩云气球100个 ¥36.50」和「12寸混玛瑙气球100个 ¥36.50」，价格完全相同，说明「彩云」在卖家口径里就等于「混色玛瑙」。多条商品标题把三个词直接连写：「批发10寸2.2g玛瑙彩云气球婚庆装饰气球彩虹玛瑙气球云彩气球」。",
            "cause": "同一套印花工艺，换一种颜料是单色玛瑙，一次上多种颜料就是彩云／混玛瑙／彩虹玛瑙。所以两者的纹路走向、边界锐度、斑块尺度应该做成同一套参数，只改色彩数量与色相分布——不要为彩云单独设计一套更柔的噪声。",
            "source": "https://www.yiwugo.com（「云彩云玛瑙气球婚庆节日派对用品婚房布置装饰乳胶汽球100个装」规格栏）；1688 商品标题「批发10寸2.2g玛瑙彩云气球婚庆装饰气球彩虹玛瑙气球云彩气球」，经 www.so.com 检索"
          },
          {
            "topic": "纹路形态是「大理石／玛瑙石纹」，不是柔和的云雾渐变——这一点与「彩云」这个名字给人的直觉相反",
            "appearance": "商品标题反复自称「大理石纹乳胶气球」（如「10寸彩云玛瑙气球ins网红婚庆生日派对装饰用品大理石纹乳胶气球」「10寸彩色云彩玛瑙乳胶气球…婚礼装饰大理石纹气球」）。婚礼纪对玛瑙气球的原文：「玛瑙气球就是把彩色气球印制成有玛瑙纹路的气球，它具有玻璃质感和鲜艳的色彩。」抖音带货话术：「这款玛瑙纹气球真的太美啦！加厚材质，不易破裂，彩云图案更是超级好看！」——注意它同时用「玛瑙纹」和「彩云图案」指同一只球。综合下来：色块之间有比较明确的条带边界和漩涡走向（石纹／油画刮刀感），色彩「鲜艳」而非粉彩，不是喷枪式的大面积平滑过渡。渲染上建议：域扭曲（domain-warp）的条带噪声，边界半锐（中等 smoothstep 宽度），而不是低频高斯模糊。",
            "cause": "名字里的「彩云」形容的是「多色交融、随机不重样」这个印象，不是气象意义上的云。真正的视觉参照物是玛瑙石的同心／流状条带。",
            "source": "https://www.hunliji.com/bai_ke/detail_8084；商品标题来自 chinagoods.com、1688.com；抖音带货文案经 www.sogou.com 检索"
          },
          {
            "topic": "花纹是印上去的（丝网／机器印刷），不是染进乳胶里——决定了它是一层浮在表面的不透明油墨",
            "appearance": "表现为：花纹色不透光、覆盖在底色之上，与底色之间不是混合而是叠印关系；高光打在油墨上和打在裸乳胶上质感略有差异；球被吹大时花纹随之拉伸变形（这一点对软体模拟很重要：纹理应该绑在参考态网格的 UV 上，跟着形变一起拉伸，而不是屏幕空间噪声）。商品标题也直接写「加厚彩云印花气球」「蓝天云朵气球12寸2.8g加厚云彩图案印花乳胶气球」。乳胶球本体工艺：「以天然胶乳为原料，经洗模、浸凝固剂、浸胶、定型、干燥、脱模等工序成型」，图案则是「先充气，再通过丝印或机器印刷图案」。",
            "cause": "「每个图案都截然不同」的物理原因就在这里——手工丝网印刷在已充气的球面上作业，没有精确定位，颜料铺展随机。微信带货文案的说法：「彩云玛瑙气球，抽象派的艺术应用在气球上，能工巧匠般的生产工艺，使每个彩云玛瑙气球的图案都截然不同。」",
            "source": "360 搜索 AI 问答（气球制作工艺及印刷流程）、抖音「气球印刷方法」、tv.sohu.com「揭秘气球制作全过程：从乳胶到印花」，经 www.so.com 检索；微信公众号带货文案经 www.sogou.com 检索；商品标题来自 1688.com"
          },
          {
            "topic": "玛瑙／彩云球常带「玻璃质感」，并且常被套进一只透明球里做双层",
            "appearance": "婚礼纪原文：「它具有玻璃质感和鲜艳的色彩，一般在外面都会包裹一层透明气球，以此做装饰比较不会给人俗气感。」对渲染的含义：这一类球的高光不是哑光的宽而散的高光，而是偏硬、偏集中的玻璃／清漆式高光，且因为外面可能再套一层透明球，会出现「两层高光」——外层球的大而锐的镜面高光，加上内层花纹球自身较弱的次级高光，两者位置略有偏移。这正好可以把现有的水晶／透明乳胶观感复用为外层。",
            "cause": "乳胶表面本身带清漆样光泽，加上印刷油墨干燥后形成的平滑膜；双层则是装饰摆件的惯常做法（气球包球）。",
            "source": "https://www.hunliji.com/bai_ke/detail_8084"
          },
          {
            "topic": "反面确认：「云朵气球」不是彩云气球，别混进来",
            "appearance": "「云朵气球」指的是印着具象蓝天白云图案的球，商品标题如「蓝天云朵气球12寸2.8g加厚云彩图案印花乳胶气球」——蓝底＋白色卡通云朵剪影，是有明确轮廓的图形印刷，不是抽象多色流纹。另外「云朵气球」在气球造型圈还指用多只白球扎成的云朵形状造型（气球云朵教程），也与材质无关。",
            "cause": "「云彩」在这个行业里是一词两用：跟在「玛瑙」后面（玛瑙彩云／云彩玛瑙）时指抽象多色流纹，单独用（蓝天云朵）时指具象云朵图案。",
            "source": "1688 商品标题「蓝天云朵气球12寸2.8g加厚云彩图案印花乳胶气球」，经 www.so.com 检索；YouTube「Balloon Cloud Tutorial/气球云朵教程」"
          },
          {
            "topic": "反面确认：「流沙气球」跟这一类完全无关，不要按材质去实现",
            "appearance": "流沙气球／亮片波波球指的是透明 PVC 波波球里／外加亮片和 LED 灯带：「透明气球上外带一圈LED灯带，灯带末尾还连着一块小小电池盒」，整体透明、夜间发光。是「透明球体＋内部离散颗粒＋自发光」的结构，跟印花乳胶球是两套东西。",
            "cause": "2017 年前后的夜市网红品，和婚庆印花乳胶球不是同一条产品线；另外它因为常灌氢气发生过多起爆燃伤人事件，在中文语境里名声偏负面。",
            "source": "经 www.sogou.com 检索的波波球／网红气球安全报道与商品描述"
          },
          {
            "topic": "「珠光」「哑光」确实也是中文气球市场的并列品类名，且「水晶」正是当前已实现的那一种",
            "appearance": "珠光气球（也叫亮光气球）：「珠光球表面附有一层珠光粉。珠光球的反射度比普通气球大，所以在灯光的照射下，更加亮一些」——即弥散的、带彩虹偏移的珠光高光，反射率高于普通球。哑光气球（亚光气球）：「对光线反射率少。看去有质感」——高光弱、宽、散。同一份分类里还并列了「水晶气球（透明纹路）」，这正是 BalloonSpace 现有的那一种观感，说明四种材质的命名体系与市场口径是对得上的。",
            "cause": "珠光是乳胶里掺珠光粉（云母／珍珠颜料）造成的多层薄膜干涉与次表面散射；哑光是表面微观粗糙度高、把镜面反射打散成漫反射。",
            "source": "搜狐网气球品类文章与百度知道问答，经 www.sogou.com 检索（查询「珠光气球 哑光气球 玛瑙气球 区别」）"
          }
        ],
        "terms": [
          "彩云气球（中文市场主名，卖家自造营销名）",
          "云彩气球（同义，常与玛瑙连用）",
          "彩云玛瑙气球 / 玛瑙彩云气球（最常见的完整商品名写法）",
          "彩虹玛瑙气球（同义，强调多色）",
          "混玛瑙气球 / 混色玛瑙（义乌购规格里与「彩云」并列同价，实为同一物）",
          "玛瑙气球 / 玛瑙纹气球（单色版，按紫色玛瑙、粉色玛瑙、蓝色玛瑙、黄色玛瑙、黑色玛瑙分 SKU）",
          "大理石纹气球（商品标题里的自称，指同一纹理）",
          "渐变色气球（婚礼纪给「彩云气球」的别名）",
          "印花气球 / 加厚彩云印花气球（工艺角度的叫法）",
          "彩绘油画气球（见于「玛瑙彩绘油画飘空气球」标题）",
          "珠光气球 / 亮光气球（pearlescent / pearl latex balloon）",
          "哑光气球 / 亚光气球（matte latex balloon）",
          "水晶气球（透明纹路，= 现有已实现的那种观感；crystal / clear latex balloon）",
          "马卡龙气球（macaron，粉彩不透明）",
          "云朵气球（≠ 彩云，指印蓝天白云具象图案，或多球扎成的云朵造型）",
          "流沙气球 / 亮片波波球 / 波波球（≠ 本类，透明球＋亮片＋LED）",
          "英文市场近义：marble latex balloon",
          "英文市场近义：agate balloon",
          "英文市场近义：tie-dye balloon",
          "英文市场近义：ombre balloon / gradient balloon",
          "英文市场近义：marbled / swirl latex balloon"
        ],
        "notes": "检索过程与可信度说明：\n\n1. 工具限制很大。内置 WebSearch 是美国索引，中文气球品类词几乎全部落空（搜「彩云气球」返回的是彩云天气 App、Facebook「彩色气球」App、太阳雨歌词）。Bing 中国站（cn.bing.com）对「玛瑙气球」只返回玛瑙石头的百科。真正出结果的是 www.sogou.com 和 www.so.com（360）。360 在第 5 次查询后弹了 captcha，我没有去破解（按规则不做），之后全部改用搜狗。淘宝／京东／1688／chinagoods 的搜索结果页是 JS 渲染的，WebFetch 只能拿到页脚，所以所有商品标题都是通过搜狗／360 的搜索结果摘要间接拿到的——标题文字可信，但我没能打开单个商品详情页去核实商详里的图文描述。\n\n2. 最意外的发现，也是最该报给需求方的：需求方把「彩云」描述成「多色玛瑙」是**对的**，而且比字面更精确——义乌购同一商品的规格列表里「12寸彩云气球100个 ¥36.50」和「12寸混玛瑙气球100个 ¥36.50」并排、同价，卖家自己就把这两个词当同一件货在卖。同时玛瑙是按单色分 SKU 的（紫色玛瑙／粉色玛瑙／蓝色玛瑙…）。所以实现上应该是**同一套 shader，只改「参与的色相数量」这一个参数**：玛瑙＝底色＋1 种花纹色，彩云＝底色＋3 种以上花纹色，随机相位。不需要为彩云另写一套噪声。\n\n3. 关于「颜色过渡的柔和程度」——这是我最想给你硬证据但**没有找到直接文本描述**的一项，中文商详没人会写「过渡柔和度」这种话。我只能从两条间接证据推断：(a) 商品标题自称「大理石纹」而不是「渐变」「晕染」「水彩」；(b) 工艺是丝网／机器**印刷**不透明油墨，不是喷涂或浸染。这两条都指向**半锐的条带边界＋漩涡走向**，而不是柔和云雾。唯一指向「柔」的是婚礼纪那句「又称渐变色气球」，但那句话的重点其实在「随机、每只不同」，不在「柔」。建议做成一个可调的边界锐度参数，默认偏锐（石纹），留出往柔调的余量。\n\n4. 搜不到的东西：没有任何权威／行业标准对这些名字下定义，全部是卖家文案和婚庆媒体的科普文；「彩云气球」在中文里是彻底的长尾词，搜索引擎首页会被彩云天气／彩云小译／中国移动彩云盘挤占，必须加「乳胶」「12寸」「玛瑙」「批发」之类的词才能逼出商品结果。小红书和知乎上的一手买家描述我没能抓到（小红书站内搜索页 WebFetch 打不开，知乎只返回了一篇泛泛的气球推荐文）。\n\n5. 顺带确认了一件对项目有用的事：「水晶气球（透明纹路）」在中文市场也是一个真实并列的品类名，也就是说 BalloonSpace 现有的那一种观感在中文口径里就叫「水晶」，和珠光／哑光／玛瑙／彩云构成一套完整且市场上真实通用的命名体系，四种新材质的命名不需要改。"
      },
      {
        "findings": [
          {
            "topic": "乳胶气球表面处理的五大家族（行业通用分类框架）",
            "appearance": "行业把乳胶气球的「颜色/表面」分成五类：standard(Fashion) 不透明、平滑、色彩鲜艳、几乎无高光；Crystal/Jewel 半透明、玻璃感、透光；Pearl/Pearlised 不透明+柔和珠光，光泽介于 matte 与 metallic 之间；Metallic 反光、略带透明；Chrome/Reflex 完全不透明、镜面级高光。",
            "cause": "这是厂商（Qualatex/Sempertex/Tuftex）产品线的实际划分，不是审美分类；每一类对应不同的胶料配方与颜料体系。",
            "source": "https://balloonacyonline.com/types-of-balloons/ ; https://www.cvlinens.com/blogs/product-101/balloon-decor-basics-everything-you-need-to-know-about-latex-balloons"
          },
          {
            "topic": "珠光（Pearl）的成因是云母，不是金属",
            "appearance": "不透明，表面是一层柔和、发暖的绸缎状光泽（satin-like luster），高光是「铺开的一大片」而不是一个锐点；有很弱的角度色偏（soft opalescence），但绝不是彩虹跳色。",
            "cause": "BalloonHQ 明确写：珠光乳胶是往乳胶里加「crushed mica」（碎云母）做出来的。云母是片状颗粒，靠薄膜干涉出光，所以色偏是低幅度、偏暖的。副作用是胶料变脆、不好扭——所以 260 长条球做不出可靠的珠光。",
            "source": "https://balloonhq.com/faq/color/"
          },
          {
            "topic": "珠光 vs 金属：颜料本质不同，光学表现也必须不同",
            "appearance": "Pearl 是「warmer sheen」、柔和虹彩、随角度轻微变色；Metallic 是「colder, crisper, more glittery under direct light」，高光更冷、更碎、更像颗粒闪。",
            "cause": "Pearl 用的是陶瓷/云母晶体（薄膜干涉），Metallic 用的是铝粉（镜面反射）。这是同一条对比在涂料行业和气球行业里的共同结论。",
            "source": "https://www.newshineballoon.com/news/matte-latex-balloon-vs-metallic-latex-balloon-vs-pearl-latex-balloon-which-sells-better.html ; 检索汇总（pearlescent vs metallic paint：金属用 aluminium powder，珠光用 ceramic crystals）"
          },
          {
            "topic": "中文产业链佐证：珠光粉 → 水性铝银浆的替代",
            "appearance": "金属色气球「不仅有很好的遮盖力，还五彩斑斓外观漂亮」；铝银浆「粒径分布窄、厚度薄，具有极高的遮盖力」。",
            "cause": "「早期乳胶气球采用珠光粉，但随着环保指标推进……水性铝银浆自然而然成为了珠光的替代品。」也就是说中文市场的「珠光球」原本就是加珠光粉（云母系）的，而「金属球」是加片状铝粉的。铝片是高遮盖的定向反射片，所以金属球更不透、高光更硬。",
            "source": "https://m.gys.cn/gongyiyuanliao/5036546854.html ; https://zhuanlan.zhihu.com/p/52260538（知乎《乳胶气球行业水性铝银浆的选择》，正文被 403，经检索摘要引用）"
          },
          {
            "topic": "中文市场对「珠光球」的经典描述",
            "appearance": "「珠光球表面附有一层珠光粉，普通球在色彩上比珠光球鲜艳，但在灯光或阳光下，珠光球反光度比普通球强，看起来会比普通球亮一些。」珠光球还有普通球没有的金色、银色。",
            "cause": "珠光粉会稀释本体颜料的饱和度（所以显色不如普通球「艳」），但显著提高整体反射率（所以「更亮」）。这对渲染是个很具体的指导：珠光 = 降饱和 + 抬整体亮度 + 宽而柔的高光，而不是简单加 specular。",
            "source": "https://zhuanlan.zhihu.com/p/27558347（知乎《气球装饰基本知识》，经检索摘要引用）"
          },
          {
            "topic": "中文教材级的品类清单（《派对与节庆场景制作基础实战·气球篇》）",
            "appearance": "乳胶气球按颜色分八类：标准色「显色度更高、颜色更纯」；珠光色「在标准色的基础上添加了珠光粉，在阳光或灯光下，看起来会比较闪亮」；马卡龙色「较标准色更浅一些」；金属色「外观看上去带有金属质感，但会有些许透明的颜色」；铬金属色「比金属色有更强的金属质感，且完全不透明」；另有荧光色、浅果色、水晶色。",
            "cause": "这是中文市场最接近官方的分类表述。注意：金属色「有些许透明」而铬金属色「完全不透明」——这条差别在中英文两边完全一致，可以直接当作两档不同的 opacity 参数。",
            "source": "https://m.pin.qq.com/read/1038493653/7 ；书：《派对与节庆场景制作基础实战：气球篇》 https://book.douban.com/subject/35317008/"
          },
          {
            "topic": "Chrome（铬）的官方光学定义",
            "appearance": "Qualatex 官方：Chrome™ 气球「durable latex balloons with reflective surfaces and radiant colors to provide metallic shine」，并且是 opaque / not see-through，「reflective shine giving the appearance the balloon is made of chrome or metal」。",
            "cause": "完全不透光的高填充金属颜料层 + 极光滑表皮。渲染上等于：透射项归零、diffuse 压到很低、specular 极高且锐、环境反射占主导。",
            "source": "https://us.qualatex.com/en-us/products/latex-balloons/chrome-balloons/（页面 fetch 被拒，经检索摘要引用）"
          },
          {
            "topic": "Sempertex Reflex：另一个「铬」的说法，以及「镜面要靠喷亮」",
            "appearance": "Reflex 是 opaque、not see through，「reflective shine giving the appearance the balloon is made of metal」，用的是「exclusive latex technology to deliver a chrome-like, reflective finish」。关键补充：「Pairing with a balloon shine product can achieve that full mirror-like metallic effect.」",
            "cause": "说明即使是铬球，出厂本体也不是完美镜面；真正的镜面观感来自表面额外的透明增亮涂层。对模拟器意义很大：镜面 = 一层清漆（clear coat）叠在有色金属层上，是双层 BRDF，不是单层。",
            "source": "https://www.aloballoons.com/What-is-the-difference-between-reflex-and-chrome-balloons-id69556407.html ; https://laballoons.com/collections/sempertex-reflex-latex-balloons（经检索摘要引用）"
          },
          {
            "topic": "哑光（Matte）：很大程度上是「氧化」而不是「材质」",
            "appearance": "「Balloon Oxidation happens when latex balloons are exposed to UV light… The latex balloons will react by breaking down, lose their shine, and instead gain a velvet sheen.」呈现「chalky muted tones」「velvet finish」。另一说法叫 oxidation bloom：「a whitish, dusty appearance」。",
            "cause": "乳胶表层被臭氧/氧/紫外破坏，形成微米级粗糙层 → 镜面反射被打散成漫反射，同时叠一层白雾（整体提亮 + 降饱和）。这解释了为什么哑光气球看起来「像蒙了一层粉」而不只是「高光变宽」。",
            "source": "https://www.rockinrobotparty.com/blog/matteballoons ; https://berklandgoods.com/blogs/guides/how-to-make-balloons-shiny"
          },
          {
            "topic": "哑光的另外两条来源：真·哑光产品线 与 双层套球",
            "appearance": "Sempertex Pastel Matte 是真正量产的哑光线，描述为「soft, chalky finish」「dreamy, soft finish」。双层套球（double stuffing）则产生「muted, chalky, matte balloon finishes」和 dusty tone。",
            "cause": "哑光有三条路径：出厂配方（加消光填料的粉彩胶料）、氧化、内外两层球叠色。三者的观感略有差别：出厂哑光颜色干净，氧化哑光偏白偏旧，套球哑光偏「脏粉色」。",
            "source": "https://sempertex.com/en/collections/globos-fiesta-textura-pastel-mate ; https://www.rockinrobotparty.com/blog/matteballoons"
          },
          {
            "topic": "水晶/透明（Crystal / Jewel）的透光层级",
            "appearance": "官方对比原话：crystal/jewel 是「translucent balloons that allow more light to go through them, compared to standard solid color latex balloons, which do not allow as much light through, or latex balloons with a pearl or metallic tone that let little light through the balloon and have a glitter finish.」Sempertex Crystal 被描述为 fully transparent + glossy finish。",
            "cause": "直接给出了一条三档透光排序：crystal > standard > pearl/metallic ≈ 几乎不透。这可以直接映射成材质的透射系数档位。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000069326-crystal-and-jewel-assortment-balloons ; https://sempertex.com/en/collections/globos-fiesta-textura-cristal"
          },
          {
            "topic": "透明球永远不会真的透明，而且欠充会更浑",
            "appearance": "「Latex is made from rubber and can never be 100% clear.」36 寸透明球必须充满到 36 寸「so the balloon appears as clear as possible」。另外用嘴吹会让内壁起雾（moisture → cloudy）。",
            "cause": "乳胶本身带雾度（haze）；壁厚越大浑浊越明显，充得越足壁越薄越透。这给了「透明度随拉伸比变化」的物理依据。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000056455-how-transparent-are-clear-latex-balloons-"
          },
          {
            "topic": "充气拉伸会让颜色变浅、让球变半透明（对模拟器最直接可用的一条）",
            "appearance": "充气时直径/长度拉伸达 500–600%，壁被拉薄到「the balloon becomes translucent」；颜色随之变浅、变不饱和。局部壁厚差异会形成可见的深色带：「The darker band is due to a wall thickness variation caused by hysteresis in the cyclic stress/strain response.」",
            "cause": "颜料是体积吸收（Beer-Lambert）：壁越薄，光程越短，吸收越少 → 颜色变浅 + 透射变高。所以在 2D 软体网格里，每个顶点的局部拉伸比（λ）应当同时驱动 alpha/透射与颜色饱和度，甚至能自然产生「应力带发暗」的效果。",
            "source": "https://balloonhq.com/faq/science/ ; 检索汇总（pigment 吸收特定波长，壁薄则色浅）"
          },
          {
            "topic": "氧化在充气后几小时内就会发生，透明球会「起雾」",
            "appearance": "「Deterioration can be seen clearly only a few hours after a balloon is inflated, as it begins to oxidize or frost.」「The oxidation of balloons generally occurs on the outside surface… The whitening of a diamond clear balloon causes a 'foggy' effect.」",
            "cause": "氧化只发生在外表面，是一层薄的散射层。若模拟器想做「新鲜/放久」两档观感，这是有据可依的：外层加一层白色前向散射，clear 球表现为雾，彩色球表现为掉光泽 + 泛白。",
            "source": "https://balloonhq.com/faq/science/ ; https://berklandgoods.com/blogs/guides/how-to-make-balloons-shiny"
          },
          {
            "topic": "玛瑙（Agate / Marble）不是表面处理，是「浸两次」的花纹",
            "appearance": "表面是大理石般的旋涡与脉络（swirls and lines / veining），多色深浅混融，「no two balloons are alike」，每一只的纹路都不同。",
            "cause": "官方解释：模具「dipped twice to create unique patterns of swirls and lines」——第二次浸胶时两种颜色的胶液互相拖曳形成流纹，所以纹路是流体拖曳形态（长条、拉丝、边界模糊），不是印刷的硬边图案。注意 Qualatex SuperAgate 已于 2024 年 7 月停产。廉价款有的是「印刷」玛瑙纹，边界会更硬。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000056353-qualatex-superagate-latex-balloons"
          },
          {
            "topic": "彩云 = 多色玛瑙，英文实际就叫 Color Clouds / Rainbow Agate / Tie Dye",
            "appearance": "商品名直接写作「Rainbow Tie Dye Balloons … Agate Marble Latex Swirl Balloons …(Color Clouds)」，也叫「Color Marble Tie Dye Swirl Effect」。观感是多色（粉/蓝/紫/黄）在同一只球上晕染、互相渗透的旋涡，比单色玛瑙更饱和、更接近扎染。",
            "cause": "同样是多色浸渍/拖曳工艺，只是参与的颜色更多，所以纹路从「黑白大理石」变成「彩虹晕染」。需求方说的「彩云＝多色玛瑙」在英文市场得到了字面印证（Color Clouds 这个 colorway 名字）。",
            "source": "https://www.amazon.com/Rainbow-Balloons-100PCS-Marble-Clouds/dp/B08GPFKQKH ; https://www.amazon.com/Rainbow-Balloons-Decoration-Wedding-Birthday/dp/B07PBJVSLP"
          },
          {
            "topic": "「真·虹彩（iridescent）」在气球行业里是铝箔球的专利，乳胶球不算",
            "appearance": "Iridescent 的定义是「printed on light-reflecting films and make luminous rainbow-like colors that appear to change colors when viewed from different angles」，而该分类下列出的全部是 foil 球，没有乳胶球。",
            "cause": "对渲染的含义很关键：珠光（pearl）不要做成强烈的彩虹跳色，那是铝箔球的观感。乳胶珠光应当是低幅度、偏暖的 sheen；如果把 iridescence 拉满，看起来就不像乳胶了。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000057550-iridescent-balloons"
          },
          {
            "topic": "Qualatex 官方色系命名（可作为「四种材质」之外的扩展参考）",
            "appearance": "官方说 solid-colour latex 覆盖「nearly 80 transparent and opaque colors: fashion, jewel, pearl, pastel, neon, metallic and chrome」。其中 Jewel 是「incredibly vibrant, rich, and dazzling… glass-like look」（Diamond Clear、Sapphire Blue、Ruby Red 等）；Pearl 是「metallic/pearlized finish」，Radiant Pearl 系列「have an iridescent shine」；Fashion 是不透明。",
            "cause": "厂商把 transparent 与 opaque 混在同一张色卡里，说明「颜色」和「表面处理」在这个行业是耦合的一个维度——同一个绿色，crystal green 和 satin green 是两个完全不同的调子。",
            "source": "https://us.qualatex.com/en-us/products/latex-balloons/ ; https://me.qualatex.com/en-gb/products/latex-balloons/solid-colour-latex/ ; https://balloonhq.com/faq/color/"
          },
          {
            "topic": "金属球的光泽会随充气而下降（一条容易被忽略的动态特征）",
            "appearance": "「Metallic balloons are very shiny and translucent, reflecting a lot of light when uninflated and a little less when inflated.」",
            "cause": "未充气时铝片密集且平行于表面，反射强；充气拉伸后铝片被稀释、取向被打乱、壁变薄，镜面反射减弱、透光增加。若模拟器里 λ 是已有量，金属材质的 specular 强度可以随 λ 单调下降。",
            "source": "https://balloonacyonline.com/types-of-balloons/（经检索摘要引用）; https://yauspark.com/blogs/news/the-difference-between-metallic-balloons-and-chrome-balloons"
          }
        ],
        "terms": [
          "珠光（球）／珠光色 = Pearl / Pearlised / Pearlized",
          "Satin Pearl（Sempertex 的珠光线名）",
          "Radiant Pearl（Qualatex 的强珠光线名）",
          "Pearlescent / Opalescent（描述珠光光学的形容词）",
          "哑光／亚光 = Matte",
          "Pastel Matte（Sempertex 真·哑光线）",
          "Fashion / Fashion Solid / Standard（不透明标准色，接近哑光的基准）",
          "Oxidation bloom / frosting（氧化起白粉，哑光的成因之一）",
          "Double-stuffed / double stuffing（双层套球做出的哑光调）",
          "玛瑙（球）／玛瑙纹 = Agate",
          "Marble（大理石纹，与 Agate 同义互换）",
          "SuperAgate（Qualatex 商品名，2024-07 停产）",
          "Swirl / Tie Dye（旋涡纹／扎染，玛瑙纹的另一种叫法）",
          "彩云 = Color Clouds（Amazon 实际 colorway 名）",
          "Rainbow Agate / Rainbow Marble / Rainbow Tie Dye（彩云的主流英文叫法）",
          "水晶／透明 = Crystal / Transparent / Diamond Clear",
          "Jewel / Jewel Tone（宝石色，透明系的另一叫法）",
          "Translucent（半透明，行业用来区分 crystal 与 standard 的关键词）",
          "金属色 = Metallic",
          "铬金属色 = Chrome（Qualatex 注册为 Chrome™）",
          "Reflex（Sempertex 对应 Chrome 的线名）",
          "Mirror balloon（Chrome 的俗称）",
          "马卡龙色 = Pastel / Macaron",
          "荧光色 = Neon",
          "Silk / Pastel Dusk（Sempertex 另两条质感线）",
          "珠光粉 = pearl pigment / mica pigment",
          "水性铝银浆 = water-based aluminium paste（金属球的颜料）",
          "Balloon shine spray / 亮光喷雾（做出镜面观感的外挂清漆）"
        ],
        "notes": "【最重要的一条】中文的四个词并不在同一个维度上，这会直接影响实现方案。珠光和哑光是**表面处理（finish）**，在厂商分类里有明确位置；玛瑙和彩云是**花纹（pattern）**，是「浸两次胶」浸出来的流纹，跟表面光泽正交。英文厂商的 finish 分类表里根本没有 agate 这一档——Qualatex 把 SuperAgate 单独列为一条印花/花纹产品线，而不是 finish。所以在模拟器里更合理的做法是两套参数：一套 BRDF（珠光／哑光／水晶／金属／铬），一套表面纹理场（素色／玛瑙／彩云）。彩云 ≈ 玛瑙的多色版，这点需求方说得没错，英文那边字面上也叫 Color Clouds，用的就是同一批 tie-dye/agate 工艺词。\n\n【意外发现，对渲染很有用】(1) 珠光的物理成因是**云母**（crushed mica），不是金属粉，所以它的角度色偏应该很弱很暖；行业里「真正的虹彩（iridescent）」被明确归给铝箔球，乳胶球不该做强彩虹跳色——这条容易做过头。(2) 哑光在西方市场长期根本不是一个出厂品类，而是**氧化**出来的（velvet sheen + 白粉），Sempertex 的 Pastel Matte 才是后来才有的真哑光线。这意味着哑光不只是「高光变宽」，还得叠一层泛白的散射层。(3) 拉伸会让壁薄到「becomes translucent」、颜色变浅，且壁厚不均会形成可见的深色带——对一个已经有 λ（拉伸比）的软体模拟器来说，这是几乎白送的真实感来源。(4) 铬球的镜面观感一部分来自**额外的亮光喷雾**，等于一层清漆，建议按双层 BRDF 建模。\n\n【搜不到的东西】1) 「玛瑙气球」「彩云气球」这两个词几乎只活在淘宝/1688/小红书，而本次可用的 WebSearch 是 US-only 索引，拿不到商品标题和详情页；1688/京东/百度百科/知乎正文均 403 或无正文。彩云的证据是靠英文侧的 Color Clouds colorway 反向印证的，不是中文一手来源。若需要一手中文证据，建议人工在淘宝/小红书搜「玛瑙气球」「彩云气球」截图，或用能访问国内站点的浏览器工具。2) Balloons Wiki 的 \"Balloon Finishes\" 页（balloons.fandom.com）是资料最全的一页，但反复超时/连接被拒，五次尝试均失败，只拿到了搜索摘要级别的片段。3) Qualatex 与 Sempertex 官网页面多次 ECONNRESET 或正文被截断，官方原话大多只能通过检索摘要或经销商页（LA Balloons、Bargain Balloons、All American Balloons）间接引用——Bargain Balloons 的支持文库实际上是本次质量最高、最可引用的来源。4) 没有找到任何厂商给出定量光学数据（反射率、雾度、折射率、颗粒粒径），全行业都只有定性描述。"
      },
      {
        "findings": [
          {
            "topic": "中文气球行业的「色泽四分类」：标准色 / 珠光色 / 水晶色 / 荧光色",
            "appearance": "这是中文市场描述气球观感的原生框架。普通（标准）球色彩更鲜艳、不透光；珠光球表面附一层珠光粉，在灯光或阳光下「反光度比普通球强，看起来会比普通球亮一些」；珠光球比普通球多出金、银两种普通球没有的金属色。普通球有红橙黄绿蓝紫白粉 8 种基本色，外加浅绿/浅蓝/浅紫/苹果绿/柠檬黄/象牙白等过渡色。",
            "cause": "珠光是在乳胶配方或表面附着珠光粉（云母钛）造成的定向反射；标准色只靠颜料本身呈色。金银色只能靠效应颜料实现，所以只存在于珠光系。",
            "source": "https://www.sohu.com/a/366750167_120021260 （《气球与气球的基本常识》，明确写「从色泽上分为标准色、珠光色、水晶色、荧光色四大类」）；另见 https://zhuanlan.zhihu.com/p/27558347 《气球装饰基本知识》搜索摘要"
          },
          {
            "topic": "珠光（pearl / pearlescent）的光学成因——这是做 shader 的关键",
            "appearance": "不是金属那种硬的镜面高光，而是「珍珠般的柔和光泽」「gentle iridescent glow」，明确区别于「harsh mirror-style reflections」。高光是一大片柔和的、边缘模糊的绸缎状亮区，而不是一个锐利小亮点，且随角度移动时带轻微色偏。",
            "cause": "珠光颜料是「基于光学干涉原理的效果颜料」：低折射率的云母（或合成云母、玻璃片、氧化铝片）作基片，外面包覆一层或多层高折射率金属氧化物（TiO₂、Fe₂O₃）。光一部分在表面直接反射，一部分穿透包覆层在各界面多次折射反射并干涉；包覆层厚度决定偏色（TiO₂ 约 100nm 偏黄、150nm 偏红）。片状颗粒平行于表面多层分布，所以反射是「一层层叠起来」的、有厚度感的，不是单一界面反射。",
            "source": "https://www.shzgf.com/ylzs/1540.html ；https://news.cnpowder.com.cn/48694.html ；https://www.newshineballoon.com/news/matte-latex-balloon-vs-metallic-latex-balloon-vs-pearl-latex-balloon-which-sells-better.html"
          },
          {
            "topic": "珠光的「粒径 → 光泽质感」映射（可直接当参数用）",
            "appearance": "细粒径 = 光泽细腻柔和、接近丝绸/缎面的连续柔光；粗粒径 = 闪烁感强，能看见一颗颗独立的闪点（glitter/sparkle）。中文气球描述用的是前者（「珠光材质的气球梦幻浪漫」），英文描述用的是「subtle shimmer / sparkle in the light」。",
            "cause": "颗粒越大，单颗片状颜料的镜面反射张角越小、能量越集中，于是分解成离散闪点；颗粒越小则统计上连成一片柔光。",
            "source": "https://www.shzgf.com/ljzs/ 对应文 https://www.shzgf.com/ylzs/1540.html （「粒径较小 → 光泽更加细腻柔和」「粒径较大 → 闪烁感更强」）；https://support.bargainballoons.com/support/solutions/articles/27000068638-latex-balloons-solid-colors （Pearl/Metallic「have a shimmering look to them that makes them sparkle in the light」）"
          },
          {
            "topic": "哑光 / 马卡龙（matte）的观感",
            "appearance": "「a chalk matte finish」——粉笔感、无光泽；「looks thicker and more textured」，看上去更厚更有质地；「a clean, understated look with zero harsh reflection」，颜色是「a natural, muted tone」。中文描述：马卡龙色气球「呈现亚光色泽，在低调中透露着淡雅」，是带灰调的低饱和色。哑光球几乎不透光，也因此「much better for logo print」。",
            "cause": "表面微观粗糙 + 高颜料/填料载量把镜面反射打散成漫反射，没有光亮涂层；中文资料说马卡龙色系「采用了特殊的染色工艺，颜色更加均匀持久」。在渲染上意味着：几乎没有清晰高光斑，只有很宽很弱的一片提亮，次表面透射也要压到很低。",
            "source": "https://balloonsa.com/latex-balloon-manufacturer/matte-balloons-manufacturer/ ；https://www.newshineballoon.com/news/matte-latex-balloon-vs-metallic-latex-balloon-vs-pearl-latex-balloon-which-sells-better.html ；https://b2bwiki.baidu.com/encyclopedic/macaron-dark-gray-balloon （马卡龙深灰球描述）"
          },
          {
            "topic": "当前已有的那一种观感是什么（水晶/透明乳胶）在行业里的准确定位",
            "appearance": "英文叫 Jewel / Crystal：「semi-transparent, so light travels through the balloon, and you may see the outlines of objects through them」，「allow light to pass through, creating a soft glow」。但它永远带一点雾：「Latex is made from rubber and can never be 100% clear.」用嘴吹进去的水汽还会进一步让它变浑。相对地 Standard/Fashion 是「opaque, so they let little light through」。",
            "cause": "乳胶本身是高分子乳液成膜，内部有散射；透明球只是不加遮盖颜料，所以是「半透+雾化」而不是玻璃。这解释了现有水晶观感为什么正确，也说明四种新材质里珠光/哑光必须把这条透射通道大幅关小。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000068638-latex-balloons-solid-colors ；https://support.bargainballoons.com/support/solutions/articles/27000056455-how-transparent-are-clear-latex-balloons- ；https://www.cvlinens.com/blogs/product-101/balloon-decor-basics-everything-you-need-to-know-about-latex-balloons"
          },
          {
            "topic": "玛瑙气球（agate balloon）到底是怎么造出来的——决定了纹路的几何形态",
            "appearance": "纹路是「swirls and lines」——漩涡与拉长的条纹，整体是大理石/玛瑙纹，颜色是几种色在球面上互相渗、互相拖曳。官方口径反复强调唯一性：「each pattern is unique to the dipping process」「no two balloons are ever exactly the same」「vary in color and marbling」。厂商口径：「The unique color blending process used in their production results in a swirling pattern of colors, making each balloon truly one-of-a-kind.」",
            "cause": "不是印刷，是**两次浸胶**：「These balloon molds are dipped twice to create unique patterns of swirls and lines.」第二次浸入的胶槽里颜色没有搅匀，模具进出液面时把未混匀的色带拖曳、剪切成漩涡，所以纹路天然是「流体拖曳」形态——沿模具进出方向被拉长、有分叉和渐变边界，而不是封闭的图案。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000056353-qualatex-superagate-latex-balloons ；https://www.balloontonghai.com/agate-color-balloon/ ；https://popsf.com/collections/qualatex-super-agates （「Marble-like swirled colors create unique balloons so no two balloons are ever exactly the same」）"
          },
          {
            "topic": "「彩云」= 多色玛瑙 = Rainbow (Super)Agate，中英对应确认",
            "appearance": "中文电商标题实测形态：「12寸彩云大理石纹玛瑙乳胶气球渐变色气球」——即「彩云」与「大理石纹/玛瑙/渐变色」并列出现在同一个 SKU 名里，指的就是多色渐变版玛瑙球。英文对应品名是 Rainbow SuperAgate / Rainbow Agate，实际配色有 Pink/Violet Rainbow、Red/Orange Rainbow、Green Rainbow、Blue Rainbow 等；单色版则叫 Blue Super Agate、Fashion Agate。",
            "cause": "同一工艺（二次浸胶）下，第二槽放两种以上颜色就得到多色漩涡；中文市场把单色/双色版叫「玛瑙」，把三色以上、颜色互相渐变过渡的叫「彩云」。所以彩云在实现上就是玛瑙的多色版本，而不是另一套工艺。",
            "source": "WebSearch 「\"彩云\" 气球 乳胶 颜色 系列 玛瑙」返回的中文商品标题「12寸彩云大理石纹玛瑙乳胶气球渐变色气球」；英文品名见 https://www.balloonsdirect.com/latex-balloons/stock-design-printed-latex-balloons/marble-agate-latex-balloons 与 https://www.instaballoons.com/collections/tie-dye-superagate-balloons"
          },
          {
            "topic": "「玛瑙」这个名字来自石头，但石头的同心环纹在气球上并不存在——别照抄石头",
            "appearance": "天然玛瑙「常见的为同心圆构造，具有不同颜色构成的纹带状块体」；按纹路分：缟玛瑙「表面具有较宽的、平行层状的条带状花纹，常为黑白相间或红白相间」，缠丝玛瑙「条纹十分细窄，如游丝一般」，苔纹玛瑙是苔藓状/树枝状图案。而气球玛瑙的实拍与官方描述全部只提 swirls / lines / marble，没有任何一处提到同心环。",
            "cause": "石头的同心带是矿液由外向内逐层沉积形成的；气球的纹是液态胶在模具进出时被剪切拖曳形成的，两者物理机制完全不同。做 shader 时若加同心环会立刻「不像气球」。可借鉴的只有「宽带（缟）+ 极细游丝（缠丝）两种尺度并存」这一条构图经验。",
            "source": "https://zh.wikipedia.org/zh-hans/%E7%BC%9F%E7%8E%9B%E7%91%99 ；https://baike.baidu.com/item/%E7%8E%9B%E7%91%99/262428 ；https://zhuanlan.zhihu.com/p/663156557"
          },
          {
            "topic": "「套球 / double stuffing」产出的是什么——它根本不产生纹路",
            "appearance": "结果是**一个混合后的纯色**，不是图案：「a unique mix of the two」，「Think of it like mixing two colors in a paint palette」。外层色主导（「the outer balloon is usually the dominant shade」）。白色套在绿色外面得到柔和的粉彩绿，白套金得到奶茶色/米褐。附带两个可见特征：一是球体明显更厚更实、更不透光；二是「Layering balloons removes the balloon nipple」——顶端那个小乳突被外层抹平了。",
            "cause": "两层乳胶膜叠加 = 两次颜色滤光（乘性混色），外层离观察者近所以权重大；因为是整面均匀叠加，任何位置的混合比都一样，所以不可能出现条纹或漩涡。另外双层更耐氧化，「Double stuffed balloons don't oxidize as fast as regular balloons」。",
            "source": "https://meagannichole.com/double-stuffing-balloons/ ；https://balloonblowout.com/double-stuffed-balloons-tutorial-charts-videos-how-to/ ；https://www.cvlinens.com/blogs/styling-tips/how-to-make-double-stuffed-balloons-and-custom-balloon-colors-diy-balloon-tutorial"
          },
          {
            "topic": "套球的一个例外情形：外层用透明/水晶球",
            "appearance": "外层透明时内层颜色透出来，整体被描述成「an elegant glossy, crystal-like effect」，有明显的**层间纵深感**：高光落在外层表面，颜色却来自内层，两者在视觉上分离。业内还有一条经验：内层塞白球时，半透明外层会显得特别干净（「it looks neat when outer balloons are semi-see through」）。",
            "cause": "两层膜之间有一层空气间隙，外层贡献一次独立的镜面反射，内层贡献颜色和第二次反射，于是高光与色层不在同一深度——这正是「玻璃感/水晶感」的来源。如果要在 shader 里做「珠光」和「玛瑙」的高级感，这个「高光层与颜色层分离」的思路比单纯调 roughness 更有效。",
            "source": "https://www.bobochachaballoon.com/double-stuffing-balloons-a-unique-balloon-decoration-to-try/ ；https://balloons.online/blog/how-to-double-stuff-your-balloons/"
          },
          {
            "topic": "「泼颜料 / 水转印（hydro dipping）」产出的图案，与浸胶玛瑙的差别",
            "appearance": "水面漂一层漆膜，用牙签/竹签划出漩涡再把球按进去。关键差别有三条：(1) 纹路尺度**可控且双峰**——「minimal swirling produces larger blocks of color」，划得越多「more colors and swirls」越细碎，典型成品是大色块之间夹着极细的丝状脉络；(2) 边界**锐利、高对比**，因为是不相溶的漆膜在水面被拉断，纹是羽状/分叉的细丝，不是渐变过渡；(3) 覆盖**不完整且各向异性**——图案集中在浸入的那一面，顶部常留空白，需要转着球「两次浸」才能包满，接缝处纹路会对不上。「The marble effect is different and unique every time!」",
            "cause": "水面漆膜是二维流体被剪切后转印到三维曲面上，属于「贴图投影」；而浸胶玛瑙是三维液体在拔模时沿重力/拔出方向被拉伸，纹路天然顺着球的一个轴向拉长、且首尾连续包满整球。**结论给渲染用**：玛瑙材质的纹路应当是沿一个主轴拉长、无缝包裹全球、边界柔和渐变；若要做「泼漆」感则相反，要高对比细丝 + 明显的方向性覆盖。",
            "source": "https://realitydaydream.com/marble-paint-dipping/ ；https://simplecraftyfun.com/2016/04/diy-marble-balloons/ ；https://craftychica.com/2020/03/hydro-dipping-diy/"
          },
          {
            "topic": "商业「扎染 tie-dye 气球」有两条完全不同的产线，别混为一谈",
            "appearance": "铝膜（foil/mylar）版是**印刷**的：「motifs are printed on both faces of the balloon」，图案规整、可重复、两面一样。乳胶版则直接沿用玛瑙工艺——Qualatex 的产品线就叫「Tie-Dye SuperAgate」，商家话术是「Marble and tie dye are all the rage」。也就是说英文市场里 tie-dye 与 agate/marble 在乳胶球上是同一个东西的两个叫法。",
            "cause": "铝膜是平面薄膜先印刷再热合，所以能做精确图案；乳胶是浸胶成型，无法印细节，只能靠色胶互渗。这一条直接回答了需求方的「彩云=多色玛瑙」：在乳胶球语境下，扎染/大理石/玛瑙/彩云本质是同一族外观。",
            "source": "https://www.instaballoons.com/collections/tie-dye-superagate-balloons ；https://www.burtonandburton.com/balloons/tie-dye.aspx ；https://topsmalibu.com/products/12-marble-balloons （成分写「Natural latex, tie-died」）"
          },
          {
            "topic": "充气程度会改变颜色与纹路——模拟器里必须跟 λ 联动",
            "appearance": "未充气或充气不足时球色明显更深；充满到标称尺寸才是「真色」。厂商页面直接写着未充气的球比图片上暗，充气后才与图片一致。行业说法：「When balloons are underinflated, this will change and often darken the tone of the balloon. The true colour of the balloon only shows when the balloon is fully inflated.」透明球同理，「filled to its full capacity so the balloon appears as clear as possible」。",
            "cause": "拉伸使乳胶膜变薄，单位面积颜料量下降 → 透射增加、饱和度和明度都上升（本质是 Beer-Lambert，厚度随 λ² 下降）。对玛瑙材质还有第二重后果：纹路本身会随球面一起被**各向异性**拉伸，条带在环向变宽、颜色变淡，靠近赤道最明显，靠近喉道被压缩加深。",
            "source": "https://www.balloontonghai.com/agate-color-balloon/ （未充气偏暗的免责说明）；https://balloons.online/know-how/colour-of-balloons-look-nothing-like-the-picture-online-/ （经 WebSearch 摘要，页面本体 403）；https://support.bargainballoons.com/support/solutions/articles/27000056455-how-transparent-are-clear-latex-balloons-"
          },
          {
            "topic": "「iridescent」在气球行业专指铝膜，不要拿它去做乳胶珠光",
            "appearance": "「Iridescent balloons are foil balloons printed on light-reflecting films」，产生「luminous rainbow-like colors that appear to change colors when viewed from different angles」——是强烈的、随视角整体翻色的彩虹效果。乳胶珠光只是「subtle shimmer / gentle glow」，色偏幅度小得多。",
            "cause": "iridescent 膜是宏观多层光学膜，整片面积相位一致，所以翻色是整体性的；珠光是微米级片状颜料随机取向分散在体相里，统计平均后只剩柔和的偏色。**给需求方的提醒**：如果他们说「珠光」时脑子里想的是 iridescent 那种彩虹翻色，那是另一种材质，做出来会不像乳胶气球。",
            "source": "https://support.bargainballoons.com/support/solutions/articles/27000057550-iridescent-balloons ；https://jackandjinn.in/blogs/news/balloon-basics-unveiled-latex-vs-metallic-vs-chrome-a-party-pros-guide"
          },
          {
            "topic": "乳胶球的基础成膜工艺（解释为什么膜薄、为什么颜色是体色而非表面色）",
            "appearance": "膜非常薄且均匀——「a very thin layer of latex is desired, so the forms are immersed only for a few seconds」，模具「inserted and removed at carefully controlled speeds to avoid trapping air bubbles and to achieve an even, thin coating」。颜色是**混在胶里**的：「pigments are mixed into the latex」，成分是「fine metal oxide powders or organic dyes」。",
            "cause": "模具先加热、浸凝固剂（水+钙盐+皂+滑石粉；钙盐是真正的凝固剂，皂使胶膜铺展均匀，滑石便于脱模），再浸乳胶，凝固剂使橡胶在模具表面凝成薄片。对渲染的含义：气球的颜色本质是**体吸收**（薄膜内部染色），高光是另一套独立的表面项；珠光粉是混入体相或附着表层的效应颜料，玛瑙纹是体相里的颜色分布不均——三者在 shader 里应当分成「体色/纹路」与「表面反射」两层来搭。",
            "source": "https://www.madehow.com/Volume-2/Balloon.html ；https://balloonhq.com/faq/making/ ；https://www.borunballoon.com/news/how-latex-balloons-are-made-inside-the-factory-manufacturing-process.html"
          },
          {
            "topic": "珠光在中文乳胶气球行业的实际配方已经在变",
            "appearance": "中文行业文章指出：早期乳胶气球用珠光粉，后来逐渐转向水性铝银浆（更环保），颜色除基本色外还有浅绿/浅蓝/浅紫等，以及金、银这类金属色。",
            "cause": "这意味着中文市场所谓「珠光球」里其实混了两种光学：真·云母钛干涉珠光（柔和、带色偏）和铝片金属反光（更亮、更中性、更接近 chrome）。做材质时可以把「珠光」拆成一个从柔和干涉到金属反光的连续参数，而不是一个固定外观。",
            "source": "https://zhuanlan.zhihu.com/p/52260538 《乳胶气球行业水性铝银浆的选择》（经 WebSearch 摘要，知乎正文 403）"
          }
        ],
        "terms": [
          "珠光气球 / pearl latex balloon / pearlized balloon / pearlescent balloon",
          "珠光粉、云母钛珠光颜料 / pearl pigment、mica-titanium pearlescent pigment",
          "哑光气球、亚光气球、马卡龙气球 / matte latex balloon、chalk matte finish、macaron balloon",
          "玛瑙气球、大理石纹气球 / agate balloon、marble balloon、SuperAgate（Qualatex 品名）、Marblez（Orbz 铝膜品名）",
          "彩云气球、多色玛瑙、渐变色玛瑙 / Rainbow Agate、Rainbow SuperAgate、Multicolor Marbled Agate",
          "扎染气球 / tie-dye balloon、Tie-Dye SuperAgate（乳胶版与玛瑙同物）",
          "水晶气球、透明气球 / Jewel、Crystal、Clear latex（半透明，非全透）",
          "标准色球、普通球 / Standard、Fashion（不透光）",
          "金属色球、铬光球 / Metallic、Chrome、Mirror finish",
          "荧光气球 / Fluorescent、Neon balloon",
          "幻彩／镭射（铝膜专属）/ Iridescent（foil only，非乳胶）",
          "套球、双层球 / double stuffing、double-stuffed balloon",
          "二次浸胶 / double dipping（玛瑙纹的成因工艺）",
          "水转印、泼漆大理石 / hydro dipping、marble paint dipping",
          "缟玛瑙（宽平行带）/ banded agate、onyx；缠丝玛瑙（极细游丝）/ sardonyx、fine-threaded agate；苔纹玛瑙 / moss agate",
          "凝固剂浸渍 / coagulant dip（钙盐+皂+滑石粉）",
          "气球乳突 / balloon nipple（套球会把它抹平）"
        ],
        "notes": "【最有价值的三条结论，优先看】\n1. 「彩云 = 多色玛瑙」在工艺上被证实了：中文 SKU 标题实测形态是「12寸彩云大理石纹玛瑙乳胶气球渐变色气球」，英文对应 Rainbow SuperAgate。所以在 shader 里彩云不需要独立实现，它就是玛瑙把色槽从 1~2 色扩到 3+ 色、并让相邻色带之间做渐变过渡。\n2. 玛瑙纹的几何必须是「流体拖曳」而不是「石头同心环」。天然玛瑙确实是同心圆构造（缟玛瑙宽平行带、缠丝玛瑙极细游丝），但气球玛瑙是二次浸胶时未混匀的色胶被模具拔出剪切拖出来的，所有官方描述只说 swirls / lines / marble，没有一处提同心环。照抄石头会立刻失真。\n3. 「套球」与「泼颜料」产出的图案是两个极端，需求方如果拿这两类参考图混在一起给你，会互相打架：套球 = 完全没有纹路的乘性混色纯色 + 更厚更不透 + 顶端乳突被抹平；泼颜料 = 高对比锐边细丝 + 覆盖不完整有方向性。真正对应「玛瑙」观感的是二次浸胶，即边界柔和、沿一个主轴拉长、无缝包满全球。\n\n【搜不到 / 需要下一步补的】\n- **没有任何来源给出条带宽度相对球径的量化比例**，也没有给漩涡的圈数、分形维数之类的数字。所有厂商与零售页面都只有定性词（swirls、lines、marble、one-of-a-kind）。我刻意没有编造数字。若要拿到这个比例，只能自己去抓 30~50 张 Qualatex SuperAgate / Rainbow Agate 的实拍图做像素测量（建议按「球径归一化后测色带的环向宽度分布」），这是可执行的下一步，但需要图像处理而不是检索。\n- Qualatex 官网 us.qualatex.com 直接 ECONNRESET，拿不到官方产品文案；nmcolor.com（气球种类解析）ECONNREFUSED。\n- 知乎（zhuanlan.zhihu.com/p/27558347、/p/52260538）、balloons.online、cattex.com、balloonsdirect 详情页均返回 403，只能用 WebSearch 摘要间接引用，相关 finding 的 source 里我已标注「经 WebSearch 摘要」。\n- WebSearch 是 US-only，中文电商（1688 / 淘宝 / 小红书）基本打不进去，「彩云气球」只捞到一条商品标题。若要更硬的中文品类证据，建议换一条能直连 1688/小红书的通道再搜一轮。\n\n【意外发现】\n- bargainballoons 的页面注明 Qualatex 已于 2024 年 7 月停产（\"As of July 2024, Qualatex has been discontinued\"）——这条我未做第二来源交叉验证，当作线索看待，不影响外观结论，但如果产品侧想拿 Qualatex 当官方参考基准，要先核实。\n- 中文珠光球的配方正在从珠光粉转向水性铝银浆，意味着市面「珠光球」实际横跨「柔和云母干涉」到「铝片金属反光」两种光学。把珠光做成一个可调参数而不是单一固定外观，更贴合中文市场的真实观感分布。\n- 透明乳胶「永远做不到 100% 透明」（Latex...can never be 100% clear），现有水晶观感里如果没有那层雾，就已经偏离真实乳胶了。\n- 充气程度直接改颜色：欠充更暗、充满才是真色。项目里已经有 λ（拉伸比），四种材质的颜色/纹路都应当挂到 λ 上，玛瑙纹还要做各向异性拉伸（赤道环向变宽变淡、喉道压缩加深）。"
      },
      {
        "findings": [
          {
            "topic": "品类落位：珠光/哑光/玛瑙/彩云 在中英文市场分别对应什么",
            "appearance": "【中文侧】乳胶气球按表面效果分：标准色、水晶(透明，表面有水晶般纹路)、珠光(带珠光效果，反光度比普通球强、看起来更亮，但色彩不如普通球鲜艳)、金属(金属质感)、马卡龙/糖果色(低饱和粉彩)。你们现在的「水晶/透明乳胶」正好是清单里的『水晶气球』。\n【英文侧】Qualatex 官方把实色乳胶分成 fashion / jewel / pearl / pastel / neon / metallic / chrome 七种 finish；matte(哑光)被描述为 soft, velvety appearance with no shine or reflection；chrome 是 reflective surface / metallic shine；pearl 是 pearlized sheen。\n【玛瑙】= agate / marble balloon，英文商品页描述为 special dipping process that creates unique swirled color patterns like marbles, and no two balloons are alike——即漩涡状双色/多色纹，每只都不一样。\n【彩云】中文侧没有权威定义，但英文最接近的品类是 Rainbow Agate Marble Latex Balloon（12 inch, color marble tie dye swirl effect），并且该商品的色号列表里真的有一个叫 \"clouds\"。所以需求方说的『彩云=多色玛瑙』在品类上站得住：它就是把玛瑙的双色漩涡换成 3~5 色的彩虹漩涡。\n【渲染上的结论】四种材质不是四套 shader，而是两个正交轴：表面反射项(珠光=窄高光+虹彩、哑光=宽而暗)× 反照率场(纯色 / 玛瑙单色纹 / 彩云多色纹)。建议在片元里做成 uniform 开关而不是四个分支。",
            "cause": "制造工艺决定了这个正交性：珠光/哑光是乳胶配方里加不加珠光颜料、脱模剂哑光处理，改的是表面微观粗糙度与颜料；玛瑙/彩云是浸渍(dipping)时多色乳胶混流，改的是体色分布。两者在工厂里是不同工序，所以可以任意组合(市面上确实有『哑光玛瑙』)。",
            "source": "http://www.nmcolor.com/news/shownews.php?id=394 ; https://us.qualatex.com/en-us/products/latex-balloons/solid-color-latex/ ; https://blog.sina.com.cn/s/blog_823c8e280101dhca.html ; https://balloons.online/latex-balloons/printed-themed-latex-balloons/marble-agate-latex-balloons/ ; https://www.momoparty.com/products/fashion-marble-agate-latex-balloon-mix ; https://www.amazon.com/Rainbow-Balloons-Decoration-Wedding-Birthday/dp/B07PBJVSLP"
          },
          {
            "topic": "珠光的物理根源：珠光颜料本身就是薄膜干涉（所以珠光和虹彩共用一套数学）",
            "appearance": "珠光乳胶球的观感：不是金属那种整片高反射，而是「半透+深度感」——高光比普通球亮但不刺眼，颜色比同色普通球偏灰/偏柔，转动时边缘会有极淡的色相漂移(偏青绿或偏品红)。绝不是彩虹色块，强度应该很克制：把虹彩项的增益控制在 0.06~0.15，只在掠射角(轮廓一圈)显出来，正对视线的中心几乎看不出色偏。\n这直接决定了着色器结构：珠光 = 现有 Blinn-Phong + 一个被 Fresnel 遮罩的薄膜干涉色，加在高光上(additive)，不要乘进 baseColor。",
            "cause": "珠光颜料(pearlescent pigment)的成分是云母薄片外面镀一层二氧化钛：particles are platelets of mica coated with a thin coating of pigment。它靠 reflect some light while remaining translucent enough to allow light to pass further below the surface 产生光泽和深度感；镀层厚度决定颜色、薄片粗细决定闪烁强度。也就是说珠光 = 一堆随机取向的微型薄膜干涉片，和肥皂泡/油膜是同一个物理，只是被乳胶基体稀释、取向随机化了 → 所以色相漂移弱、条纹被平均掉。",
            "source": "https://www.balloons2go.net/products/sempertex-pearl-latex-balloon ; https://www.vanhornmetz.com/what-are-pearlescent-pigments/ ; https://www.naturalpigments.com/artist-materials/pearlescent-pigments-how-they-work"
          },
          {
            "topic": "薄膜干涉的经验公式（可直接写进片元）",
            "appearance": "【核心公式，Alan Zucconi 推导】\n光程差 OPD = n₂ · 2d · cos(θr)\n其中 n₂ = 膜的折射率，d = 膜厚，θr = 膜内折射角。\n相长干涉条件：n₂·2d·cos(θr) = m·λ（无相移）或 = (m + ½)·λ（有相移）。\n相移只在从光疏射入光密(n_A < n_B)的界面发生，两个界面是否都发生要做异或：\n\n    float shift = 0.0;\n    if ((n1 < n2) != (n2 < n3)) shift += 0.5;   // 只有一边发生相移时加 ½\n\n【关键技巧：不要遍历波长，要遍历级次】\nZucconi 的做法是把式子反过来解 λ：与其对 400~700nm 每个波长判断是否相长，不如直接对整数级次 m 求出 λ = u/m，然后把这些波长的颜色加起来：\n\n    float u = n2 * 2.0 * d * abs(cos(thetaR));   // OPD\n    float3 color = 0.0;\n    for (int m = 1; m <= order; m++) {\n        float wavelength = u / (float(m) + shift);\n        color += spectral_zucconi6(wavelength);\n    }\n    color = saturate(color);\n\norder 取 2~3 就够，再多只是把颜色推向白。\n\n【在 2D 正交、只有伪法线的情况下怎么算 θr】\nV 恒等于 float3(0,0,1)，所以 cosI = dot(N,V) = N.z，一次 Snell 就出 cosT，不用反三角：\n\n    float cosI  = saturate(N.z);\n    float sinI2 = 1.0 - cosI * cosI;\n    float cosT  = sqrt(max(0.0, 1.0 - sinI2 / (n2 * n2)));   // n2 ≈ 1.4~1.6\n    float u     = 2.0 * n2 * d * cosT;                        // d 单位 nm，典型 250~600",
            "cause": "两束反射光(表面反射 + 膜内往返一次后出射)走的路程不同，差值就是 OPD；当 OPD 等于某个波长的整数倍时该波长相长、其余相消，于是白光被『挑』掉一部分变成彩色。视角越斜 cos(θr) 越小 → OPD 变小 → 相长波长变短 → 颜色往蓝移，这就是转动肥皂泡/珠光面颜色会变的原因。膜厚 d 直接线性缩放所有级次，所以 d 是最好用的『调色旋钮』。",
            "source": "https://www.alanzucconi.com/2017/07/25/the-mathematics-of-thin-film-interference/ ; https://www.alanzucconi.com/2017/10/27/carpaint-shader-thin-film-interference/"
          },
          {
            "topic": "spectral_zucconi6：波长→RGB 的六项 bump 拟合（无贴图、无循环、最划算）",
            "appearance": "这是把 400~700nm 映射成 RGB 的解析拟合，12 个常数、两次 bump，比查 LUT 便宜也比 hue-shift 准。MSL 直译：\n\n    inline float3 bump3y(float3 x, float3 yoffset) {\n        float3 y = 1.0 - x * x;\n        return saturate(y - yoffset);\n    }\n\n    inline float3 spectral_zucconi6(float w) {   // w: [400,700] -> x: [0,1]\n        float x = saturate((w - 400.0) / 300.0);\n        const float3 c1 = float3(3.54585104, 2.93225262, 2.41593945);\n        const float3 x1 = float3(0.69549072, 0.49228336, 0.27699880);\n        const float3 y1 = float3(0.02312639, 0.15225084, 0.52607955);\n        const float3 c2 = float3(3.90307140, 3.21182957, 3.96587128);\n        const float3 x2 = float3(0.11748627, 0.86755042, 0.66077860);\n        const float3 y2 = float3(0.84897130, 0.88445281, 0.73949448);\n        return bump3y(c1 * (x - x1), y1) + bump3y(c2 * (x - x2), y2);\n    }\n\n更省的三项版本（精度略差，一次 bump）：\n\n    inline float3 spectral_zucconi(float w) {\n        float x = saturate((w - 400.0) / 300.0);\n        const float3 cs = float3(3.54541723, 2.86670055, 2.29421995);\n        const float3 xs = float3(0.69548916, 0.49416934, 0.28269708);\n        const float3 ys = float3(0.02320775, 0.15936245, 0.53520021);\n        return bump3y(cs * (x - xs), ys);\n    }\n\n注意 w 落在 [400,700] 之外时 saturate 会把它钳到端点，级次高的时候会一直返回红/紫端，这就是 order 不能开太大的原因。",
            "cause": "人眼三刺激曲线大致就是三个错开的钟形，所以用『1 - x²』这种抛物线 bump 去拟合既平滑又无分支；六项版本多一组 bump 是为了补上红端的第二个峰(长波段 R 通道回升)和蓝紫端的交叠，肉眼上明显比三项版少一层脏。Zucconi 明确说如果不追求物理准确，可以把这个函数换成一张 ramp 贴图做美术控制——对你们没贴图的情况，解析式反而更合适。",
            "source": "https://www.alanzucconi.com/2017/07/15/improving-the-rainbow-2/ ; https://www.alanzucconi.com/2017/10/27/carpaint-shader-thin-film-interference/"
          },
          {
            "topic": "珠光：写进你们现有片元的完整最小实现（含 lambda / boundaryDistance 的接法）",
            "appearance": "接在你们现有 Blinn-Phong 之后，新增约 15 行：\n\n    // --- 珠光 ---\n    // N: 伪3D法线, V = float3(0,0,1)\n    float cosI  = saturate(N.z);\n    float sinI2 = 1.0 - cosI * cosI;\n    float cosT  = sqrt(max(0.0, 1.0 - sinI2 / (n2 * n2)));\n\n    // 膜厚：拉伸让橡胶变薄 → 色相整体蓝移；轮廓处膜更薄\n    float d = filmThickness\n            * (1.0 / max(lambda, 0.5))          // lambda 是你们的拉伸比\n            * mix(0.75, 1.0, boundaryDistance); // 轮廓薄、中心厚\n\n    float u = 2.0 * n2 * d * cosT;\n    float3 irid = 0.0;\n    for (int m = 1; m <= 3; ++m)\n        irid += spectral_zucconi6(u / (float(m) + 0.5));   // +0.5 = 相移\n    irid = saturate(irid);\n\n    // Schlick Fresnel 做遮罩：中心几乎无色偏，掠射/轮廓才显色\n    float F = pow(1.0 - cosI, 5.0);\n    float mask = 0.15 + 0.85 * F;\n\n    // 加在高光上，不要乘 baseColor\n    float nh = saturate(dot(N, H));\n    float spec = pow(nh, 40.0) * 0.62 + pow(nh, 8.0) * 0.13;   // 你们现有的\n    color += spec * (1.0 + irid * mask * pearlGain);            // pearlGain ≈ 0.6\n    color += irid * mask * pearlAmbient;                        // pearlAmbient ≈ 0.08\n\n【更便宜的 fallback（没有 spectral 函数，3 条指令）】用 IQ 的余弦调色板直接把 Fresnel 映射成色相：\n\n    float3 palette(float t, float3 a, float3 b, float3 c, float3 dd) {\n        return a + b * cos(6.283185 * (c * t + dd));\n    }\n    float t = phaseOffset + iridFreq * pow(1.0 - cosI, 2.0);\n    float3 irid = palette(t, float3(0.5), float3(0.5), float3(1.0),\n                             float3(0.00, 0.33, 0.67));\n\n这一版没有物理意义但成本极低，缺点是色相循环太『均匀』，看起来像塑料彩虹膜而不是珠光；珠光建议还是用 zucconi6 + 低增益。",
            "cause": "用 Fresnel 当遮罩是有依据的：珠光颜料是半透明薄片，正对视线时大部分光穿透进体色、只有掠射时薄片的反射才占主导，所以色偏天然集中在轮廓。把 lambda 接进膜厚也是物理的：橡胶拉伸时体积近似守恒，面内拉伸 λ 倍则厚度按 1/λ 减薄，薄膜变薄 → OPD 变小 → 颜色蓝移。这刚好让『用力吹大的气球边缘泛青』这个真实现象免费出现。UE4 那篇实战文章也证实了这条路线：用 dot(法线, 相机向量) 造 fresnel，再用半程向量限制虹彩只出现在光源方向附近，避免『到处都在发彩虹』；作者对比了 hue shift / Rodrigues 旋转 / zucconi6 三种色彩生成法，结论是 zucconi6 the best color results by a significant margin。",
            "source": "https://80.lv/articles/building-an-iridescence-shader-in-ue4 ; https://iquilezles.org/articles/palettes/ ; https://www.alanzucconi.com/2017/10/27/carpaint-shader-thin-film-interference/"
          },
          {
            "topic": "哑光：Oren-Nayar 与 Lambert 的真实差别 + 可直接抄的 GLSL/MSL",
            "appearance": "【观感差别】Oren-Nayar 相对 Lambert 的变化是：表面显得更『平』(flatter)、边缘变暗更少(less edge darkening)、整体对比更低，暗部漫反射颜色会往亮部『渗』；最重要的是它在掠射回散射方向有一个峰(peak in back-scattering at grazing configurations)——也就是说粗糙哑光面在『光源方向 ≈ 视线方向』时会整体提亮，而不是像 Lambert 那样只由 N·L 决定。所以哑光气球不是『把 Lambert 调暗』，而是『把 Lambert 的明暗梯度压平』。\n\n【glslify 版完整实现（可直接改成 MSL，float3/inline 即可）】\n\n    #define PI 3.14159265\n    float orenNayarDiffuse(vec3 L, vec3 V, vec3 N, float roughness, float albedo) {\n        float LdotV = dot(L, V);\n        float NdotL = dot(L, N);\n        float NdotV = dot(N, V);\n        float s = LdotV - NdotL * NdotV;\n        float t = mix(1.0, max(NdotL, NdotV), step(0.0, s));\n        float sigma2 = roughness * roughness;\n        float A = 1.0 + sigma2 * (albedo / (sigma2 + 0.13) + 0.5 / (sigma2 + 0.33));\n        float B = 0.45 * sigma2 / (sigma2 + 0.09);\n        return albedo * max(0.0, NdotL) * (A + B * s / t) / PI;\n    }\n\n【更省的 Fujii 简化系数】只要 3 个点积 + 1 次除法、无三角函数：\n\n    A = 1.0 / (PI + (PI/2.0 - 2.0/3.0) * sigma);\n    B = sigma * A;                       // sigma ∈ [0,1]\n    L = rho * NdotL * (A + B * s / t);\n\nFujii 版的价值是消掉了原始定性模型的『暗环』伪影并且不破坏能量守恒。\n\n【在你们这种 2D 正交场景下】V = (0,0,1)，NdotV = N.z，整个式子塌成几条 mad，几乎没有额外开销。sigma 取 0.5~0.8 就是很明确的哑光乳胶感。",
            "cause": "Lambert 假设表面完全光滑，而现实里几乎没有完全光滑的表面。Oren-Nayar 把表面建模成大量 V 型微面，微面之间的遮挡(masking)、阴影(shadowing)和相互反射(interreflection)共同导致：正对视线方向的微面更容易同时被照亮和被看到 → 回散射增强；而斜视时被遮挡的比例增加 → 边缘不再按 cos 掉到零那么快 → 边缘变暗减弱。乳胶哑光球的表面正是被脱模粉/哑光处理做出的微观粗糙面，所以这个模型是对症的。",
            "source": "https://raw.githubusercontent.com/glslify/glsl-diffuse-oren-nayar/master/index.glsl ; https://mimosa-pudica.net/improved-oren-nayar.html ; https://www.cs.columbia.edu/CAVE/publications/pdfs/Oren_SIGGRAPH94.pdf ; https://www1.cs.columbia.edu/CAVE/projects/oren/ ; https://www.shadertoy.com/view/ltfyD8"
          },
          {
            "topic": "哑光：「降高光指数 + 降增益」够不够？rim light 该怎么办？",
            "appearance": "【结论：方向对，但只做一半会错】降指数必须和降增益同时做，因为粗糙度增加的物理后果被明确描述为高光瓣变得 wider and dimmer（更宽更暗）——只降指数不降增益会得到一坨发灰的大亮斑，看起来像塑料而不是哑光橡胶。建议：\n\n    // 水晶(现状)\n    float spec = pow(nh, 40.0) * 0.62 + pow(nh, 8.0) * 0.13;\n    // 哑光\n    float spec = pow(nh,  8.0) * 0.07 + pow(nh, 2.5) * 0.05;\n\n即指数 ÷5、增益 ÷8 左右，两瓣都保留(宽瓣负责『有一点点油光』，去掉会变成纸)。\n\n【rim light：不要删，要『摊开压低』】源里的关键句是 the edges-are-brighter Fresnel effect diminishes somewhat with rougher surfaces —— 粗糙面把 Fresnel 反射散射开了，观察者无法清晰分辨出那一圈轮廓光，但它并没有消失。所以：\n\n    // 水晶: 窄而亮\n    float rim = pow(1.0 - saturate(N.z), 5.0) * 0.50;\n    // 哑光: 宽而暗\n    float rim = pow(1.0 - saturate(N.z), 2.0) * 0.16;\n\n还可以用 boundaryDistance 把 rim 直接摊成一条宽带而不是一根细线：\n\n    float rimBand = smoothstep(0.0, matteRimWidth, boundaryDistance);   // width ≈ 0.25\n    rim = (1.0 - rimBand) * 0.16;\n\n【可读性参数】做 rim 时 roughness 落在 0.25~0.4 能得到一条『读得出来』的轮廓光；更低会收紧、更高会摊开到看不见。哑光气球取 0.35~0.45 比较像。",
            "cause": "Fresnel 在掠射角反射率升高是所有电介质共有的，和粗糙度无关；但粗糙面的微面法线方向分散，掠射方向的反射被打散到一个很宽的立体角里，于是能量还在、峰值被摊平。这就是为什么『哑光没有轮廓光』是错的观感直觉——哑光只是把轮廓光从一根线变成一片雾。",
            "source": "https://marmoset.co/posts/basic-theory-of-physically-based-rendering/ ; https://marmoset.co/posts/physically-based-rendering-and-you-can-too/ ; https://novedge.com/blogs/design-news/v-ray-tip-v-ray-fresnel-rim-lighting-for-physically-accurate-edge-definition"
          },
          {
            "topic": "玛瑙纹：经典 marble = |sin(freq·p + turbPower·turbulence)| 的原始参数",
            "appearance": "【最经典、最便宜的一条式子（lodev 原版，C 代码）】\n\n    double xPeriod = 5.0;    // x 方向条带频率\n    double yPeriod = 10.0;   // y 方向条带频率 → 条带走向 = atan2(xPeriod, yPeriod)\n    double turbPower = 5.0;  // 扭曲强度，0 = 纯直条纹\n    double turbSize = 32.0;  // 湍流初始尺度\n\n    xyValue = x*xPeriod/W + y*yPeriod/H + turbPower * turbulence(x,y,turbSize)/256.0;\n    sineValue = 256 * fabs(sin(xyValue * 3.14159));\n\n对应的 turbulence：\n\n    double turbulence(double x, double y, double size) {\n        double value = 0.0, initialSize = size;\n        while (size >= 1) { value += smoothNoise(x/size, y/size) * size; size /= 2.0; }\n        return 128.0 * value / initialSize;\n    }\n\n【四个参数刚好就是需求方要的四个旋钮】\n- 种子 seed  → 给 uv 加一个每球随机的 float2 偏移（玛瑙球的卖点就是 no two balloons are alike）\n- 条带频率  → (xPeriod, yPeriod)，其模长控制密度、方向控制纹路走向\n- 扭曲强度  → turbPower，0~8；乳胶玛瑙球是大尺度漩涡，建议 3~6 且 octave 少\n- 锐度      → 对 |sin| 结果取 pow(s, sharp)，sharp ∈ [1,6]；或用 smoothstep(a,b,s) 做硬边\n\n【octave 数怎么选（直接对应观感）】2~3 个 octave 得到平滑、大开大合的脉络，像抛光大理石；5~8 个 octave 加入细节、更像天然石头；4~5 折中。乳胶玛瑙球是浸渍出来的大漩涡、几乎没有细碎纹理，所以 **2~3 个 octave 就对了**，开多了会变成花岗岩。",
            "cause": "湍流(fbm 的绝对值和)把本来笔直的正弦条纹在相位上做随机位移，于是条纹被揉成蜿蜒的脉络——这就是大理石/玛瑙纹的视觉本质：它是『被扰动的层理』，不是随机噪声。真实玛瑙也确实是二氧化硅一层层沉积后被地质应力扭曲形成的带状构造，所以这个模型在物理上也是对的类比。取 abs 让正弦的正负两半都变成亮带，产生玛瑙特有的『成对镜像条带』。",
            "source": "https://lodev.org/cgtutor/randomnoise.html ; https://shaders.com/docs/components/marble ; https://people.wku.edu/qi.li/teaching/446/cg13_texturing.pdf ; https://redirect.cs.umbc.edu/~ebert/691/Au00/Notes/procedural.html"
          },
          {
            "topic": "玛瑙纹：域扭曲（IQ domain warping）——让纹路从『大理石』升级到『玛瑙』",
            "appearance": "【IQ 的原始代码，一字不改】\n\n    float pattern(in vec2 p, out vec2 q, out vec2 r) {\n        q.x = fbm(p + vec2(0.0, 0.0));\n        q.y = fbm(p + vec2(5.2, 1.3));\n        r.x = fbm(p + 4.0*q + vec2(1.7, 9.2));\n        r.y = fbm(p + 4.0*q + vec2(8.3, 2.8));\n        return fbm(p + 4.0*r);\n    }\n\n递进关系是 f(p)=fbm(p) → f(p)=fbm(p+fbm(p)) → f(p)=fbm(p+fbm(p+fbm(p)))。那些偏移常数(5.2,1.3,1.7,9.2,8.3,2.8)没有数学意义，只是为了让每次 fbm 取值互不相关；4.0 是扭曲强度。\n\n【给你们的紧凑版（只依赖 material-space uv，形变不变）】\n\n    float agate(float2 uv, float2 seed, float freq, float warp, float sharp) {\n        float2 p = uv * freq + seed;\n        float2 q = float2(fbm(p),                        fbm(p + float2(5.2, 1.3)));\n        float2 r = float2(fbm(p + warp*q + float2(1.7, 9.2)),\n                          fbm(p + warp*q + float2(8.3, 2.8)));\n        float t = fbm(p + warp * r);\n        float s = abs(sin(3.14159 * (dot(uv, float2(5.0, 10.0)) + 5.0 * t)));\n        return pow(s, sharp);\n    }\n\n一层 warp(只算 q，不算 r)就已经很像玛瑙了，可以省掉 r 的两次 fbm；两层留给『高配』开关。\n\n【关键点】因为 uv 是 material-space 的([0,1]²、随形变不变)，纹路会像真的画在橡胶上一样跟着拉伸走，气球吹大时纹路自然被拉开——这正是真实玛瑙球的行为，也是不能用屏幕空间噪声的原因。可以额外乘一点 lambda 到 freq 上来模拟『拉伸后纹路变淡』：freq / mix(1.0, lambda, 0.3)。",
            "cause": "域扭曲是用一个噪声场去偏移另一个噪声场的采样位置。单纯的 fbm 是各向同性的『云』，加了 warp 之后局部被拉伸/旋转/挤压，产生纤维状、漩涡状、层理状的结构——这正是流体混合(乳胶浸渍时两种颜色互相卷入)留下的痕迹。所以域扭曲不只是『看起来像』，它在数学上就是在模拟一次混合流动的结果。",
            "source": "https://iquilezles.org/articles/warp/"
          },
          {
            "topic": "fbm / hash / value noise：可直接粘进 MSL 的紧凑实现",
            "appearance": "【fbm，IQ 原版（优化形式）】\n\n    float fbm(in vecN x, in float H) {\n        float G = exp2(-H);\n        float f = 1.0, a = 1.0, t = 0.0;\n        for (int i = 0; i < numOctaves; i++) { t += a * noise(f * x); f *= 2.0; a *= G; }\n        return t;\n    }\n\nG = 2^(-H) 是增益，H 从 0→1 时 G 从 1→0.5；G=0.5(即 H=1)给出最『地形感』的结果，图形程序员通常直接硬编 G=0.5。玛瑙要平滑脉络，建议 G = 0.55~0.65、octaves = 3。\n\n【hash（正弦版，最短）】\n\n    inline float hash21(float2 p) {\n        return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453);\n    }\n\n这是江湖上最常见的 hash，来自 Shadertoy 的 Dave_Hoskins，可能源自 W.J.J. Rey 的 y = [(a+x)sin(bx)] mod 1 的简化。已知缺陷：p 的取值范围太大或太小时会失去随机性。你们 uv ∈ [0,1]² 再乘 freq，范围很小很可控，够用。\n\n【hash（无正弦、整数位版，Blackle Mori；跨 GPU 更稳）】\n\n    #define FK(k) floatBitsToInt(cos(k)) ^ floatBitsToInt(k)\n    float hash(vec2 p) {\n        int x = FK(p.x); int y = FK(p.y);\n        return float((x - y*y) * (x*x + y) - x) / 2.14e9;\n    }\n\nMSL 里把 floatBitsToInt 换成 as_type<int>(...)。如果你们发现 Apple GPU 上 sin 的低位行为和别处不一致导致纹路不同，换这个。\n\n【2D value noise（+ IQ 的五次插值，比 smoothstep 更平滑、二阶连续）】\n\n    inline float vnoise(float2 p) {\n        float2 i = floor(p), f = fract(p);\n        float2 u = f*f*f*(f*(f*6.0 - 15.0) + 10.0);        // 五次 Hermite\n        float a = hash21(i);\n        float b = hash21(i + float2(1.0, 0.0));\n        float c = hash21(i + float2(0.0, 1.0));\n        float d = hash21(i + float2(1.0, 1.0));\n        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);\n    }\n\n（基础版可以直接用 mix 线性插值，但会看到明显的网格棱；五次插值多花两次乘加就消掉了。）",
            "cause": "fbm 之所以像自然纹理，是因为自然界的很多场都近似自相似：把同一个噪声在频率×2、幅度×G 下叠加，得到的功率谱按 1/f^β 衰减，和真实岩石/云/地形的谱一致。hash 的原理是 sin 的低位在放大后足够混乱可以当随机用；它的脆弱之处也在这里——低位信息在不同 GPU 的 sin 实现下不一定一致，这是移植到 Metal 时要留意的点。五次多项式 6t⁵-15t⁴+10t³ 在端点一阶和二阶导都为零，所以格点处不会出现噪声梯度的突变(经典 Perlin 的可见网格伪影)。",
            "source": "https://iquilezles.org/articles/fbm/ ; https://iquilezles.org/articles/morenoise/ ; https://blog.42yeah.is/rendering/noise/2023/01/02/hash-and-noise.html ; https://suricrasia.online/blog/shader-functions/ ; https://gist.github.com/patriciogonzalezvivo/670c22f3966e662d2f83"
          },
          {
            "topic": "玛瑙的另一条路：Voronoi / smooth Voronoi 做同心带",
            "appearance": "真实玛瑙除了脉络还有『同心带』(一圈一圈围绕空腔)。如果想要这种观感，用 voronoi 距离场做条带比 sin+turbulence 更像：\n\n【IQ 标准 voronoi】\n\n    float voronoi(in vec2 x) {\n        ivec2 p = floor(x); vec2 f = fract(x);\n        float res = 8.0;\n        for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {\n            ivec2 b = ivec2(i, j);\n            vec2 r = vec2(b) - f + hash2f(p + b);\n            float d = dot(r, r);\n            res = min(res, d);\n        }\n        return sqrt(res);\n    }\n\n【IQ smooth voronoi（用指数软最小值替代 min，条带过渡不会有折线）】\n\n    float smoothVoronoi(in vec2 x) {\n        ivec2 p = floor(x); vec2 f = fract(x);\n        float res = 0.0;\n        for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {\n            ivec2 b = ivec2(i, j);\n            vec2 r = vec2(b) - f + hash2f(p + b);\n            float d = length(r);\n            res += exp2(-32.0 * d);\n        }\n        return -(1.0/32.0) * log2(res);\n    }\n\n常数 32.0 就是锐度旋钮：越大越接近硬 voronoi，越小越糊。\n\n【做成同心带】\n\n    float v = smoothVoronoi(uv * cellFreq + seed);\n    float bands = abs(sin(3.14159 * v * bandCount + warp * fbm(uv * 3.0)));\n    bands = pow(bands, sharp);\n\n【成本警告】9 次 hash + 9 次 length，比 sin+fbm 贵 3~5 倍。2D 气球片元数不多的话可以接受，但如果只想要一种玛瑙观感，**优先用 sin+domain warp**，voronoi 留作第二种预设。\n\n【voronoise：把两者并成一个旋钮】IQ 的 voronoise 用 (u,v) 两个参数在 value noise 和 voronoi 之间连续插值，u=1,v=1 是 voronoi 味、v→0 是噪声味，可以只暴露一个『石感』滑杆：\n\n    float noise(in vec2 x, float u, float v) {\n        vec2 p = floor(x); vec2 f = fract(x);\n        float k = 1.0 + 63.0 * pow(1.0 - v, 4.0);\n        float va = 0.0, wt = 0.0;\n        for (int j=-2; j<=2; j++) for (int i=-2; i<=2; i++) {\n            vec2 g = vec2(float(i), float(j));\n            vec3 o = hash3(p + g) * vec3(u, u, 1.0);\n            vec2 r = g - f + o.xy;\n            float d = dot(r, r);\n            float w = pow(1.0 - smoothstep(0.0, 1.414, sqrt(d)), k);\n            va += w * o.z; wt += w;\n        }\n        return va / wt;\n    }\n\n（25 次采样，最贵的一档，慎用。）",
            "cause": "Voronoi 的距离场天然形成围绕特征点的等值环，取 sin/fract 后就是同心带——和玛瑙在空腔壁上逐层沉积的成因同构。IQ 特别指出 voronoise 的 jitter 是为了打散底层网格结构、减少格子伪影，这在低频大尺度纹理上尤其重要，否则会看出方格。硬 min 会在两个特征点等距处产生一阶不连续(折线)，指数软最小值把它抹平，所以 smooth 版更适合做『流动的』玛瑙带。",
            "source": "https://iquilezles.org/articles/smoothvoronoi/ ; https://iquilezles.org/articles/voronoise/"
          },
          {
            "topic": "彩云：把一条噪声值映射成多色渐变而不显脏（这是四种材质里最容易翻车的一个）",
            "appearance": "【为什么会脏 —— 根因明确】在 sRGB 里直接 mix 两个颜色，中点会穿过去饱和的灰：蓝→黄经过灰、红→绿经过棕、红→蓝的中点是发灰的紫而不是鲜艳的紫。原因是 RGB 描述的是屏幕硬件而不是感知。多色 ramp 每多一个色标就多一个『脏中点』，这就是彩云最容易做成泥巴色的原因。\n\n【方案 A（推荐，最省）：IQ 余弦调色板 —— 根本不做插值，所以没有中点】\n\n    float3 palette(float t, float3 a, float3 b, float3 c, float3 d) {\n        return a + b * cos(6.283185 * (c * t + d));\n    }\n    // a=亮度偏置, b=对比度, c=振荡次数(色相圈数), d=相位(色相起点)\n\n可用参数集（IQ 原文给的）：\n    a=(0.5,0.5,0.5) b=(0.5,0.5,0.5) c=(1,1,1) d=(0.00,0.33,0.67)   // 全彩虹\n    a=(0.5,0.5,0.5) b=(0.5,0.5,0.5) c=(1,1,1) d=(0.00,0.10,0.20)   // 窄色域、柔和\n    a=(0.8,0.5,0.4) b=(0.2,0.4,0.2) c=(2,1,1) d=(0.00,0.25,0.25)   // 暖调双循环\n\n彩云建议用第二组的思路：**把 d 的三个分量拉近**(比如 0.00,0.12,0.24)，得到相邻色相的柔和过渡而不是整条彩虹，这样才像『云』不像『彩虹糖』。c 取 0.6~1.0（不足一圈），避免色相绕回来撞色。\n\n【方案 B：真·色标 ramp，但在 Oklab 里插值】需要精确指定 3~5 个品牌色时用。Björn Ottosson 原版转换：\n\n    // linear sRGB -> Oklab\n    l = 0.4122214708*r + 0.5363325363*g + 0.0514459929*b;\n    m = 0.2119034982*r + 0.6806995451*g + 0.1073969566*b;\n    s = 0.0883024619*r + 0.2817188376*g + 0.6299787005*b;\n    l_ = cbrt(l); m_ = cbrt(m); s_ = cbrt(s);\n    L = 0.2104542553*l_ + 0.7936177850*m_ - 0.0040720468*s_;\n    A = 1.9779984951*l_ - 2.4285922050*m_ + 0.4505937099*s_;\n    B = 0.0259040371*l_ + 0.7827717662*m_ - 0.8086757660*s_;\n\n    // Oklab -> linear sRGB\n    l_ = L + 0.3963377774*A + 0.2158037573*B;\n    m_ = L - 0.1055613458*A - 0.0638541728*B;\n    s_ = L - 0.0894841775*A - 1.2914855480*B;\n    l = l_*l_*l_; m = m_*m_*m_; s = s_*s_*s_;\n    r = +4.0767416621*l - 3.3077115913*m + 0.2309699292*s;\n    g = -1.2684380046*l + 2.6097574011*m - 0.3413193965*s;\n    b = -0.0041960863*l - 0.7034186147*m + 1.7076147010*s;\n\n（Ottosson 声明代码为 public domain / MIT。）\n【优化】色标是常量，可以在 CPU 侧预先转成 Oklab 传进 uniform，片元里只做 mix + 一次 Oklab→sRGB，cbrt 完全省掉。\n【多色相时用极坐标】Oklab 走直线、OKLCh 沿色相环走弧线；多色相的鲜艳渐变一般 OKLCh 更好(只需把 (A,B) 转成 (C=length, h=atan2) 再插值 h)。\n\n【方案 C：分段 smoothstep 硬边带】玛瑙球的真实观感其实是『几块颜色互相卷入』而不是连续渐变，所以彩云也可以：\n\n    float t = agate(uv, seed, freq, warp, 1.0);   // 不做 pow 锐化\n    float3 col = c0;\n    col = mix(col, c1, smoothstep(0.28, 0.36, t));\n    col = mix(col, c2, smoothstep(0.52, 0.60, t));\n    col = mix(col, c3, smoothstep(0.74, 0.82, t));\n\n每段过渡窄(0.08 宽)，中点停留时间短 → 脏色几乎看不见，即使在 sRGB 里插值也没事。这是最便宜的『不显脏』做法，也最像真实的多色玛瑙。\n\n【必做：抖动】低对比度的大面积渐变在 8bit 输出上一定会带状化。Jorge Jimenez 的 interleaved gradient noise，2 条指令：\n\n    float gradientNoise(in vec2 uv) {\n        return fract(52.9829189 * fract(dot(uv, vec2(0.06711056, 0.00583715))));\n    }\n    // 输出前\n    color += (1.0/255.0) * gradientNoise(fragCoord.xy) - (0.5/255.0);\n\n减去半个量化步长是为了不把整体提亮。注意要用 **屏幕坐标** fragCoord 而不是 material-space uv，否则抖动会跟着气球形变一起动、变成可见的爬行纹理。不要用 Bayer 有序抖动，它的固定图案人眼很容易察觉。",
            "cause": "sRGB 的三个通道是硬件原色的线性组合，不是感知均匀的；两个高饱和色的 RGB 中点在感知上往往落在色域内部的低饱和区，于是看起来发灰发脏。Oklab 是为『感知距离≈欧氏距离』设计的，明度与饱和度都近似均匀，所以插值路径不会塌进灰轴。余弦调色板则绕开了插值本身：颜色是三条相位错开的余弦的采样，每个通道独立连续变化，永远不会三通道同时向中值收敛，所以结构上就不会出现脏中点——这也是它在 shader 里这么流行的真正原因。带状化是量化误差在低梯度区域对齐成等值线造成的，加一个不超过一个量化步长的噪声就把边界打散成随机抖动。",
            "source": "https://iquilezles.org/articles/palettes/ ; https://bottosson.github.io/posts/oklab/ ; https://www.conic.style/oklch-gradients/ ; https://huebert.io/blog/oklch-vs-oklab-vs-hsl ; https://www.toolbox365.net/tutorials/gradient-banding-and-oklch/ ; https://blog.frost.kiwi/GLSL-noise-and-radial-gradient/ ; https://bartwronski.com/2016/10/30/dithering-part-three-real-world-2d-quantization-dithering/ ; https://www.shadertoy.com/view/ftKfzc"
          },
          {
            "topic": "整体架构建议：四种材质在一个片元里怎么组织（总成本估算）",
            "appearance": "【两轴分解，不要写四个 shader】\n  反照率场 albedo(uv): 纯色 | agate(单色 ramp) | agate(多色 ramp)\n  表面项   surface(N,H): 水晶(窄亮高光+窄rim) | 珠光(+薄膜干涉) | 哑光(Oren-Nayar + 宽暗高光 + 宽暗rim)\n  四种材质 = {纯色×水晶} {纯色×珠光} {纯色×哑光} {agate×单色} {agate×多色}\n\n【骨架】\n\n    // 1. 体色\n    float t = (matMode >= AGATE) ? agate(uv, seed, freq, warp, sharp) : 0.0;\n    float3 albedo = (matMode == AGATE)  ? mix(colA, colB, t)\n                  : (matMode == CLOUD)  ? rampMulti(t)      // 方案 A/B/C\n                                        : baseColor;\n    // 2. 漫反射\n    float diff = (matMode == MATTE) ? orenNayar(L, V, N, 0.6, 1.0)\n                                    : saturate(dot(N, L));\n    // 3. 高光（指数与增益走 uniform，不走分支）\n    float nh = saturate(dot(N, H));\n    float spec = pow(nh, specE0) * specG0 + pow(nh, specE1) * specG1;\n    // 4. rim\n    float rim = pow(1.0 - saturate(N.z), rimPow) * rimGain;\n    // 5. 珠光叠加\n    if (matMode == PEARL) spec *= (1.0 + irid * mask * pearlGain);\n    // 6. 合成 + 抖动\n    float3 col = albedo * diff + spec + rim * rimTint;\n    col += (1.0/255.0) * gradientNoise(fragCoord.xy) - (0.5/255.0);\n\n【成本】水晶/哑光 ≈ 现状 +5 指令；珠光 +约 40(3 次 spectral_zucconi6)；玛瑙/彩云 +约 3×fbm×3 octave ≈ 9 次 vnoise ≈ 90 指令。2D 全屏气球片元量小，M 系列 GPU 完全吃得下；如果要省，玛瑙只用一层 domain warp(q，不算 r)能砍掉 2/3。\n\n【四组起始参数（可直接当预设）】\n  水晶: specE=(40, 8) specG=(0.62, 0.13) rimPow=5 rimGain=0.50\n  珠光: specE=(40, 8) specG=(0.55, 0.16) rimPow=4 rimGain=0.40  n2=1.45 d=380nm order=3 pearlGain=0.6\n  哑光: specE=(8, 2.5) specG=(0.07, 0.05) rimPow=2 rimGain=0.16  sigma=0.6\n  玛瑙: 继承哑光或水晶的表面项 + freq=3.5 warp=4.0 sharp=2.5 octaves=3 G=0.6\n  彩云: 同玛瑙 + 4 色标窄过渡 ramp（方案 C）或 IQ 调色板 c=0.8 d=(0,0.12,0.24)",
            "cause": "把材质拆成『体色场 × 表面项』符合制造工艺的实际分解（浸渍决定体色、配方与表面处理决定光泽），所以这套参数化能自然覆盖市面上存在的组合（哑光玛瑙、珠光玛瑙等），而写死四个分支就做不到。用 uniform 驱动指数/增益而不是 if 分支，也避免了 Metal 上的分支发散。",
            "source": "综合自本次调研：https://us.qualatex.com/en-us/products/latex-balloons/solid-color-latex/（finish 与色系正交）、https://marmoset.co/posts/basic-theory-of-physically-based-rendering/（粗糙度对高光与 Fresnel 的影响）、https://iquilezles.org/articles/warp/、https://www.alanzucconi.com/2017/10/27/carpaint-shader-thin-film-interference/"
          }
        ],
        "terms": [
          "珠光气球 / pearl balloon / pearlised latex balloon / pearlized（Qualatex 官方 finish 名：pearl）",
          "珠光颜料 / pearlescent pigment / interference pigment（云母+TiO₂ 薄片）",
          "哑光气球 / 亚光气球 / matte balloon / matte finish（Qualatex 标准色里的 matte，描述为 soft velvety, no shine）",
          "玛瑙气球 / 大理石纹气球 / 云石气球 / agate balloon / marble balloon / marble agate latex balloon / tie-dye swirl balloon",
          "彩云气球 / 彩虹玛瑙 / rainbow agate balloon / rainbow marble balloon / color marble tie dye swirl balloon（Amazon 该品类的一个色号就叫 \"clouds\"）",
          "水晶气球 / crystal balloon / transparent latex（= 你们现在的观感）",
          "金属气球 / metallic balloon；铬/电光 / chrome balloon；宝石色 / jewel；马卡龙 / macaron / pastel；标准色 / standard / fashion",
          "薄膜干涉 / thin-film interference；虹彩 / 彩虹色 / iridescence；光程差 / optical path difference (OPD)",
          "分形布朗运动 / fractal Brownian motion / fbm；湍流 / turbulence",
          "域扭曲 / domain warping（Inigo Quilez）",
          "值噪声 / value noise；沃罗诺伊 / 泰森多边形 / Voronoi / Worley / cell noise；voronoise",
          "余弦调色板 / cosine palette / cosine gradient（IQ）",
          "感知均匀色彩空间 / Oklab / OKLCh（Björn Ottosson）",
          "交错梯度噪声 / interleaved gradient noise（Jorge Jimenez）；抖动 / dithering；带状化 / banding",
          "Oren-Nayar 粗糙漫反射模型；Fujii 改进版 / improved Oren-Nayar",
          "回散射 / back-scattering；边缘变暗 / edge darkening；轮廓光 / rim light"
        ],
        "notes": "【搜不到的东西】\\n1. 中文电商检索基本失效：WebSearch 是美国索引，淘宝/1688/拼多多的商品页几乎搜不到，「彩云气球」没有拿到任何权威中文定义。知乎(zhuanlan.zhihu.com/p/27558347)和 balloons.online、balloonwarehouse 的分类页都返回 403/404，nmcolor.com 那篇中文气球分类文章 WebFetch 超时，只能靠搜索摘要引用。\\n2. 因此「彩云=多色玛瑙」这个说法我只能**间接**印证：英文对应品类 Rainbow Agate Marble Latex Balloon（12寸、color marble tie dye swirl effect），且其色号列表里确实有一个叫 \"clouds\"。建议需求方那边直接拿一张实物图来定标，我这边给的是「多色玛瑙」的渲染方案，如果他们心里的彩云其实是**渐变+珠光**（类似 iridescent foil 那种整片变色），方案要换成珠光+低频多色 ramp，而不是玛瑙纹。\\n3. Medium 那篇 iridescent shader breakdown (sunnless) 403、Shadertoy 页面 403，Dave Hoskins 的 \"Hash without Sine\" 原文拿不到，所以我没有给那套 0.1031/0.1030 常数的 hash（不想给无法溯源的代码）；替代给了 Blackle Mori 的整数位 hash（有源）。\\n\\n【意外发现，都挺有用】\\nA. **珠光和虹彩是同一个物理**。珠光颜料就是云母薄片镀二氧化钛，本身就是薄膜干涉；所以不需要为珠光单独发明一套 hack，直接用 thin-film 那套公式、把强度压到 0.06~0.15 并用 Fresnel 遮罩就是珠光，放开强度就是肥皂泡。着色器里可以共用一个分支，只差一个 gain uniform。\\nB. **拉伸比 lambda 可以物理地接进珠光**。橡胶拉伸时体积近似守恒，面内拉 λ 倍则厚度按 1/λ 减薄 → 薄膜变薄 → OPD 变小 → 色相蓝移。把 d 除以 lambda，就免费得到「用力吹大的气球边缘泛青」这个真实现象。这是这次调研里最划算的一条，你们已有的 lambda 正好用上。\\nC. **「降指数」在源里的准确表述是 wider and dimmer**——粗糙度增加时高光瓣同时变宽**和**变暗。只降指数不降增益会得到一坨发灰大亮斑。我给的哑光参数是指数÷5、增益÷8。\\nD. **哑光的 rim 不能删**。Marmoset 的原话是 the edges-are-brighter Fresnel effect diminishes somewhat with rougher surfaces，因为粗糙面把 Fresnel 散射开了，能量还在、峰值被摊平。所以哑光是「宽而暗的一片雾」，不是「没有轮廓光」。这一条很容易做错。\\nE. **行业趋势**：2026 年气球市场哑光需求第一次排到第一，chrome 作为点缀第二，珠光在下滑（hicomemphis.com/academy/balloon-color-trends-2026/）。如果只能先做两种，建议先做哑光和玛瑙。\\nF. **玛瑙球的 octave 数要少**。shaders.com 的经验是 2~3 octave 出平滑大脉络(抛光大理石)、5~8 出细碎石头感。乳胶玛瑙球是浸渍大漩涡、几乎没有细纹，**开 2~3 就对了**，开多会变成花岗岩——这是新手最容易调错的参数。\\nG. **抖动必须用 fragCoord 而不是 material-space uv**。否则抖动图案会跟着气球形变一起走，变成可见的爬行纹理。彩云那种大面积低对比渐变不加抖动一定会带状化。\\nH. **MSL 移植注意**：floatBitsToInt → as_type<int>()；saturate 在 Metal 里存在可直接用；fract(sin(...)) 这套 hash 的随机性依赖 sin 的低位，跨 GPU 不保证一致，如果发现 Apple GPU 上纹路和参考图对不上，换整数位 hash。\\nI. Zucconi 明确说 spectral_zucconi6 可以整个换成一张 ramp 贴图做美术控制。你们没有贴图系统，反而是解析式更合适——这次算是「限制刚好把你推向更好的方案」。"
      }
    ]
  },
  "workflowProgress": [
    {
      "type": "workflow_phase",
      "index": 1,
      "title": "调研"
    },
    {
      "type": "workflow_phase",
      "index": 2,
      "title": "汇总"
    },
    {
      "type": "workflow_agent",
      "index": 1,
      "label": "调研:pearl-cn",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a32f16c929c445409",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910566,
      "queuedAt": 1789606908956,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "三件值得注意的事。 一、中文气球圈对「珠光气球」的描述极度同…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n用**中文**调研「珠光气球」。搜索词至少覆盖：珠光气球、珍珠光气球、金…",
      "promptFramed": false,
      "lastProgressAt": 1789607459068,
      "tokens": 93358,
      "toolCalls": 43,
      "durationMs": 545940,
      "resultPreview": "{\"findings\":[{\"topic\":\"珠光气球的定义：标准色胶料 + 珠光粉（这是中文市场唯一被反复转载的权威描述）\",\"appearance\":\"外观上=一只不透明的标准色气球，表面罩了一层「更亮」的光泽。中文原话：珠光色是「在标准色的基础上添加了珠光粉，在阳光或灯光下，看起来会比较闪亮」；「珠光球反光度比普通球强，看起来会比普通球亮一些」。反过来「普通球在色彩上比珠光球鲜艳」——珠光球的本体色相比标准球偏淡、偏奶白，饱和度被压低。对渲染的含义：底色用标准色但把饱和度降 10~20%、明度抬一点（像掺了一点半透明白粉），再叠一层广域柔光。\",\"cause\":\"珠光粉（云母基珠光颜料）是半透明的片状薄片，遮盖力弱（行业数据：珠光粉用量 2~5% 即可，但「侧重装饰性，遮盖力较弱」，弱于铝粉）。它不替换底色，而是漂浮在底色之上散射光线，所以既加了亮度、又冲淡了纯色。\",\"source…"
    },
    {
      "type": "workflow_agent",
      "index": 2,
      "label": "调研:matte-cn",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a50cbd0e15a3be75a",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910549,
      "queuedAt": 1789606908956,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "【抓取障碍】知乎（zhihu.com / zhuanlan.zhihu.com）、百度百…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n用**中文**调研「哑光气球」。搜索词至少覆盖：哑光气球、马卡龙气球、奶…",
      "promptFramed": false,
      "lastProgressAt": 1789607429736,
      "tokens": 91722,
      "toolCalls": 39,
      "durationMs": 519186,
      "resultPreview": "{\"findings\":[{\"topic\":\"「哑光」＝「亚光」，是同一个词的两种写法，不是两种气球\",\"appearance\":\"非亮光面。表面「有点发毛，像磨砂玻璃的表面那样」。反光率低，光线模糊不明显，光向四周各个方向发射，光感柔和、不刺眼。与「亮光／高光」相对。\",\"cause\":\"汉语词汇的异写，行业内两种写法混用（电商标题里 哑光气球／亚光气球 指同一种货）。光学上指低镜面反射率、以漫反射为主的表面。\",\"source\":\"https://baike.baidu.com/item/%E5%93%91%E5%85%89/4931881（百度百科「哑光」，正文经搜索摘要获得，页面本身 403）；https://www.sohu.com/a/544872075_160288（究竟是「亚光」还是「哑光」）；https://www.zhihu.com/question/420014668…"
    },
    {
      "type": "workflow_agent",
      "index": 3,
      "label": "调研:agate-cn",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a371a17f87bfb39f8",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910756,
      "queuedAt": 1789606908956,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "搜到的意外发现： 1. 中文市场里「玛瑙 / 云彩 / 彩云 / 大理石…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n用**中文**调研「玛瑙气球」。搜索词至少覆盖：玛瑙气球、玛瑙纹气球、大…",
      "promptFramed": false,
      "lastProgressAt": 1789607775441,
      "tokens": 137794,
      "toolCalls": 81,
      "durationMs": 862313,
      "resultPreview": "{\"terms\":[\"玛瑙气球（最主流叫法）\",\"玛瑙纹气球\",\"云彩气球 / 云彩乳胶气球\",\"彩云气球 / 彩云玛瑙气球 / 玛瑙彩云气球\",\"大理石纹气球 / 大理石气球\",\"单色玛瑙气球（1688 用来区分「一色+白」那一档）\",\"彩虹玛瑙气球\",\"渐变色气球（婚礼纪百科对「彩云气球」的别称）\",\"艺术气球（1688 标题里的泛称）\",\"油漆气球 / 云彩印花气球（1688 标题里带出的工艺词）\",\"双层玛瑙气球（强调外面那层透明胶皮）\",\"加厚玛瑙气球（2.2g / 2.8g / 3.3g / 3.4g / 3.5g 档）\",\"agate balloon / agate print balloon\",\"marble balloon / marbled balloon / marble swirl balloon\",\"SuperAgate / Super Agate（Qualate…"
    },
    {
      "type": "workflow_agent",
      "index": 4,
      "label": "调研:cloud-cn",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a749f7ff4f40dab2e",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910806,
      "queuedAt": 1789606908957,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "检索过程与可信度说明： 1. 工具限制很大。内置 WebSearch 是美…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n用**中文**调研「彩云气球」。搜索词至少覆盖：彩云气球、云朵气球、彩虹…",
      "promptFramed": false,
      "lastProgressAt": 1789607364810,
      "tokens": 78905,
      "toolCalls": 34,
      "durationMs": 451679,
      "resultPreview": "{\"findings\":[{\"topic\":\"「彩云气球」确实是中文气球市场里真实存在的品类名（但属于行业营销名，非标准分类）\",\"appearance\":\"婚礼纪百科对「婚房气球种类」的原文定义：「彩云气球又称渐变色气球，气球表面的颜色呈现的都是随机模式，可以说每一个气球都是独一无二的。」即：一只球上颜色随机分布、没有两只一样。1688／义乌购／淘宝／苏宁上有大量在售 SKU，标题如「12寸彩云气球100个」「10寸彩云玛瑙气球ins网红婚庆生日派对装饰用品大理石纹乳胶气球」「彩云气球 儿童玩具气球 云彩气球 厂家直销12寸3.5克加厚玛瑙气球」。阿里1688「彩云气球」聚合页显示 651 条产品。常见规格为 10寸／12寸，胶重 2.2g／2.8g／3.2g／3.5g 的加厚款——加厚意味着乳胶本体偏不透明、颜色更实，不像水晶球那样透光。\",\"cause\":\"这是派对／婚庆用品行业自己…"
    },
    {
      "type": "workflow_agent",
      "index": 5,
      "label": "调研:en-finishes",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a5a39c18cbbd2e78d",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910903,
      "queuedAt": 1789606908957,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "【最重要的一条】中文的四个词并不在同一个维度上，这会直接影…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n用**英文**调研乳胶气球的表面处理分类：standard/crysta…",
      "promptFramed": false,
      "lastProgressAt": 1789607577759,
      "tokens": 111936,
      "toolCalls": 70,
      "durationMs": 664631,
      "resultPreview": "{\"findings\":[{\"topic\":\"乳胶气球表面处理的五大家族（行业通用分类框架）\",\"appearance\":\"行业把乳胶气球的「颜色/表面」分成五类：standard(Fashion) 不透明、平滑、色彩鲜艳、几乎无高光；Crystal/Jewel 半透明、玻璃感、透光；Pearl/Pearlised 不透明+柔和珠光，光泽介于 matte 与 metallic 之间；Metallic 反光、略带透明；Chrome/Reflex 完全不透明、镜面级高光。\",\"cause\":\"这是厂商（Qualatex/Sempertex/Tuftex）产品线的实际划分，不是审美分类；每一类对应不同的胶料配方与颜料体系。\",\"source\":\"https://balloonacyonline.com/types-of-balloons/ ; https://www.cvlinens.com/b…"
    },
    {
      "type": "workflow_agent",
      "index": 6,
      "label": "调研:en-agate",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a461d8616e688561e",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910881,
      "queuedAt": 1789606908957,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "【最有价值的三条结论，优先看】 1. 「彩云 = 多色玛瑙」在工艺…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n用**英文**调研 marble/agate/tie-dye/iride…",
      "promptFramed": false,
      "lastProgressAt": 1789607601508,
      "tokens": 98583,
      "toolCalls": 50,
      "durationMs": 688379,
      "resultPreview": "{\"findings\":[{\"topic\":\"中文气球行业的「色泽四分类」：标准色 / 珠光色 / 水晶色 / 荧光色\",\"appearance\":\"这是中文市场描述气球观感的原生框架。普通（标准）球色彩更鲜艳、不透光；珠光球表面附一层珠光粉，在灯光或阳光下「反光度比普通球强，看起来会比普通球亮一些」；珠光球比普通球多出金、银两种普通球没有的金属色。普通球有红橙黄绿蓝紫白粉 8 种基本色，外加浅绿/浅蓝/浅紫/苹果绿/柠檬黄/象牙白等过渡色。\",\"cause\":\"珠光是在乳胶配方或表面附着珠光粉（云母钛）造成的定向反射；标准色只靠颜料本身呈色。金银色只能靠效应颜料实现，所以只存在于珠光系。\",\"source\":\"https://www.sohu.com/a/366750167_120021260 （《气球与气球的基本常识》，明确写「从色泽上分为标准色、珠光色、水晶色、荧光色四大类」）；另见…"
    },
    {
      "type": "workflow_agent",
      "index": 7,
      "label": "调研:shader-tech",
      "phaseIndex": 1,
      "phaseTitle": "调研",
      "agentId": "a5edffe7a68794f6d",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789606910734,
      "queuedAt": 1789606908957,
      "attempt": 1,
      "lastToolName": "StructuredOutput",
      "lastToolSummary": "【搜不到的东西】\\n1. 中文电商检索基本失效：WebSearch 是美国…",
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n先用 ToolSearch 加载 WebSearch 与 WebFetch：ToolSearch({query: \"select:WebSearch,WebFetch\", max_results: 5})。\n中文检索用 WebSearch 直接搜中文词；有价值的页面再用 WebFetch 读正文。\n**必须真的搜，不要凭记忆作答**；每条 finding 都要有来源。\n\n调研**渲染技法**（中英文都可以搜），目标是在一个很简单的 2D Me…",
      "promptFramed": false,
      "lastProgressAt": 1789607745204,
      "tokens": 97865,
      "toolCalls": 51,
      "durationMs": 832076,
      "resultPreview": "{\"findings\":[{\"topic\":\"品类落位：珠光/哑光/玛瑙/彩云 在中英文市场分别对应什么\",\"appearance\":\"【中文侧】乳胶气球按表面效果分：标准色、水晶(透明，表面有水晶般纹路)、珠光(带珠光效果，反光度比普通球强、看起来更亮，但色彩不如普通球鲜艳)、金属(金属质感)、马卡龙/糖果色(低饱和粉彩)。你们现在的「水晶/透明乳胶」正好是清单里的『水晶气球』。\\n【英文侧】Qualatex 官方把实色乳胶分成 fashion / jewel / pearl / pastel / neon / metallic / chrome 七种 finish；matte(哑光)被描述为 soft, velvety appearance with no shine or reflection；chrome 是 reflective surface / metallic shine；…"
    },
    {
      "type": "workflow_agent",
      "index": 8,
      "label": "汇总规格",
      "phaseIndex": 2,
      "phaseTitle": "汇总",
      "agentId": "aebbe93f06b86fc42",
      "model": "claude-opus-5",
      "state": "done",
      "startedAt": 1789607778642,
      "queuedAt": 1789607776986,
      "attempt": 1,
      "promptPreview": "背景：macOS 上的 2D 软体气球模拟器 BalloonSpace。气球是 2D 多边形网格，用 Metal 画，\n观感目标是「像一只真实的乳胶气球贴在桌面上」。现在只有一种观感（水晶／透明乳胶）。\n需求方要求实现四种材质：珠光、哑光、玛瑙、彩云（彩云被描述为「多色玛瑙」）。\n要点：这是**中文市场的气球品类名**，英文市场未必有完全对应的词。\n\n\n下面是七条调研线程的原始结果（JSON）：\n\n[\n  {\n    \"findings\": [\n      {\n        \"topic\": \"珠光气球的定义：标准色胶料 + 珠光粉（这是中文市场唯一被反复转载的权威描述）\",\n        \"appearance\": \"外观上=一只不透明的标准色气球，表面罩了一层「更亮」的光泽。中文原话：珠光色是「在标准色的基础上添加了珠光粉，在阳光或灯光下，看起来会比较闪亮」；「珠光球反光度比普通球…",
      "promptFramed": false,
      "lastProgressAt": 1789608211117,
      "tokens": 114883,
      "toolCalls": 0,
      "durationMs": 432474,
      "resultPreview": "# BalloonSpace 六材质着色器实现规格\n\n面向马上要改 shader 的工程师。所有数值都是可直接填进 uniform 的起始值，标注「起始值」的都允许调，标注「硬约束」的改了会失真。\n\n---\n\n## 0. 总原则：两个正交轴，不是六套 shader\n\n调研里最重要的一条结论：中文市场那四个词不在同一个维度上。\n\n- 珠光、哑光、金属、水晶是**表面处理**（finish，工厂配方 + 表面粗糙度）\n- 玛瑙、彩云是**花纹**（pattern，浸胶时多色乳胶混流，改的是球皮里的体色分布）\n\n英文厂商的 finish 分类表里根本没有 agate 这一档，Qualatex 把 SuperAgate 单列为印花产品线。工艺上两者是不同工序，所以市面上真的存在「哑光玛瑙」「珠光玛瑙」。\n\n**实现上因此拆成两层：**\n\n```\nalbedo(uv, λ)   ← 体色场：纯色 /…"
    }
  ],
  "totalTokens": 825046,
  "totalToolCalls": 368
}