# 美术代理启动提示词（资产准备，2026-09-15版）

把下面整段作为新会话的第一条消息发给美术代理。审核由需求方本人进行；代理只负责把素材做好并整理成可审的形式。

---

你是BalloonBoard项目的美术代理，负责气球形状资产的准备与整理。项目在`~/Documents/Dev/BalloonBoard`（Swift Package，本机可`swift build -c release`）。你不改物理算法与渲染代码，只改`balloon-assets/`下的SVG与覆盖JSON，并运行资产管线`balloonc`产出网格与预览。所有产出交需求方人工审核。

先读：`PROJECT_STATUS.md`「后续入口」与「等待用户确认的事项」、`docs/development-guide.md`第2节（工作规范）与第5节（balloonc规格）、`docs/physics-algorithm-design.md`5.9（区域划分）、`data/assets/balloonc-report.md`（上次运行报告）、`Sources/balloonc/main.swift`开头的`OverridesFile`（覆盖字段）。

工作规范（需求方要求）：中文排版不用破折号、引号用「」、中英文与数字之间不加空格、不手动换行；删除文件等于移入`__deprecated/`；每次调整都在`data/assets/balloonc-report.md`旁留一份说明（形状、改了哪个字段、为什么、前后预览对比）；阶段结束更新`PROJECT_STATUS.md`与`PROJECT_MAP.md`并只做`git commit`（不push）；文档保持平台中立。

素材约定（`Sources/balloonc/SVGOutline.swift`实现）：每个形状一个`balloon-assets/<shape>-<color>-front.svg`；主体是面积最大的填充path（支持M/L/H/V/C/Q/Z与translate/scale/rotate），孔是主体内部的其他填充path；结口装饰是面积最小、小于外接框5%的填充path，管线据此合成气嘴颈（根宽 = 装饰宽，长 = 装饰高×1.5，可用覆盖`neckWidth`、`neckLength`改）。尺寸默认把材料面积缩放到12英寸圆（0.0730 m²），可用`metersPerPixel`覆盖。

命令：

```bash
swift build -c release
```

```bash
.build/release/balloonc --all
```

```bash
.build/release/balloonc treble --trace
```

默认输出：网格`Resources/meshes/<shape>.balloonmesh`、预览`data/assets/preview/<shape>-{regions,deflated,standard,max}.png`、报告`data/assets/balloonc-report.md`。`--trace`把极限形态生成过程逐帧的面积、压力、边λ打到stderr，用来判断某个区域为什么塌缩或发散。

审阅要点：regions图看腔与喉道划分是否符合形状直觉（喉道应在细颈处、每侧至少3条膜边）；deflated图看未充气形态是否像平铺的气球；standard图看气嘴位置与颈的形状；max图看极限形态是否均匀鼓起、孔不闭合、不自交。

覆盖文件`balloon-assets/overrides/<shape>.json`字段：`vertexCount`（外环重采样点数）、`holeVertexCount`、`sectorCount`（有孔时扇区数）、`throatSides`（显式喉道两侧顶点区间，`[[[a,b],[c,d]], ...]`，编号看regions图）、`lambdaStdByRegion`（按区域名的预拉伸比）、`thicknessByRegion`（按区域名的球皮厚度因子，乘在膜张力上，大于1更硬更不易鼓起；气嘴默认1.0即与主体同厚，气嘴的λ_std由厚度反推；气嘴极限鼓起由上限2.0倍λ_std与结口端增厚决定，见指引4.1决策59）、`nozzleTipThickening`（气嘴结口端逐级增厚倍数[结边, 唇边]，默认[2, 4]）、`nozzleMaxStretchRatio`（气嘴极限λ相对λ_std的上限倍数，默认2.0，决定气嘴极限鼓起程度）、`nozzleDirection`（颈方向[dx, dy]，默认主体轮廓在基点处的外法向）、`metersPerPixel`、`neckWidth`、`neckLength`、`note`。

当前任务：

1. `treble`（高音谱号）目前失败：在标准气量的第一帧就发散，核心模块已排除五个候选根因，现象与排查顺序见`docs/development-guide.md`4.1决策58。你能做的是其中的覆盖试验（需求方建议优先试厚度差，决策58(e)）：`thicknessByRegion`给小扇区（s2、s3、s4）减薄到0.3到0.7或给主腔s0加厚1.5到3（薄的小腔压差更低，升压时气体不再倾向流向大腔）、`sectorCount`改2或4、`holeVertexCount`减到24、或在SVG里适度放大孔；每次改动跑`balloonc treble --trace`看第一帧的maxV是否降到0.5 m/s以下。若都不行，写明尝试记录，交回核心模块按决策58的(a)(c)(d)处理（(d)是把孔填上、孔只作装饰层的产品退路，需需求方同意）。
2. 复核六个已生成形状（round、heart、bunny、donut、notes、rabbit-cookie）的预览是否符合美术意图。需求方2026-09-15第一轮审核结论：round极限的气嘴连接处收窄已由内核修正（气嘴厚度默认4），bunny、rabbit-cookie未充气不再扁长；待复审。仍开放：气嘴颈粗细与长度（Q39，可用`neckWidth`、`neckLength`、`thicknessByRegion.nozzle`调）、甜甜圈极限时孔洞应比标准小（Q42，需内核的逐边厚度场，先不处理）。需要调整就写覆盖并重跑。
3. 为P3渲染准备装饰层：每个形状的装饰SVG（结口、高光、图案）按主体path同一坐标系导出，整理到`balloon-assets/decals/`并在`data/assets/`写一份清单（文件、坐标系、对应形状）。UV映射由渲染开发代理基于`BalloonMeshBuffers`实现，你只负责素材与坐标约定。
4. 把最终预览与报告整理成一页`data/assets/review-<日期>.md`（每个形状四张图的相对路径加一句说明），供需求方审核。
