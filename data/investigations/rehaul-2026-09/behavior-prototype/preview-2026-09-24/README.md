# 2.x动态预览视频

日期2026-09-24，Claude Opus 5.5，任务标识`V2-PREVIEW`，worktree分支`claude/v2-preview-2026-09-24`（基点main `32e8405`）。本目录让需求方在产品接入前用视频目检2.x data原型的手感与观感：物理来自data原型（`Kernel.swift`、`World.swift`、`P3ContactMath.swift`取自`32e8405`，即决策279为止，摩擦P3-A尚未合入，全部视频μ=0），画面来自产品渲染器`BalloonRenderer.render(texture:)`的离屏路径，另有一组同一场景脚本下legacy 1.x与2.x的并排对照。`Sources`、`Tests`、`Package.swift`、`Kernel.swift`、`World.swift`均未改动，因此没有跑产品测试。结论只限下列脚本化场景，不等于产品手感验收。

## 管线

1. 记录（`V2SequenceMain.swift`，`record-v2.sh`）：data原型runner按场景脚本建World，构造与第二阶段和P3-B runner相同（271面构造与共享充气参考、只保留knot距离行、1.x标准态惯性质量按乳胶三角面积份额分配、空气阻力0.5ρ·0.47·A_normal、tau=0.04、重力g×重量/惯性）；步长为原型默认dt=1/120s每帧2子步，诊断全关（`WorldDiagnostics.none`，只改诊断字段，不改提交状态），单线程Accelerate。每两帧写一帧，得到60帧每秒的序列：`<名>.json`为清单（场景、标题、说明、源提交、起止时间、相机、地面、墙、各球形状与颜色与顶点数、求解状态、CPU秒），`<名>.bin`为float32帧（光标最多两个，每球fill、标志位与资产顺序的边界顶点坐标；Kernel状态的前vertexCount个粒子就是资产边界顶点）。抓取与移动用P3-B的`HandAnchor`，光标目标每帧按P3-0斜坡铺开；充放气用`World.setFill`斜坡。
2. 渲染（`SequenceRenderMain.swift`，`render.sh`）：把`Sources/BalloonCore`、`Sources/BalloonMeshKit`编成静态库，再把`Sources/BalloonSpace`除`main.swift`外的全部源文件原样与驱动一起编成离屏工具，因此不需要给产品加dev参数。每帧由2.x边界顶点构造`BalloonSnapshot`：腔的λ取边界周长除以（标准关键帧周长/λ_std），与1.x `lambdaMean`同式；腔的形态参数按多边形面积套1.x `Region.shapeParameter`；喉道取几何伸长（周长除以资产`unstretchedEdgeLength`）并沿用相邻腔的形态参数；气嘴框架按结口与唇两对顶点，同1.x `makeSnapshot`。渲染到`bgra8Unorm`纹理后读回，用CoreGraphics叠在纯色背景、地面、墙、光标与文字上，以原始BGRA管道送ffmpeg（libx264，yuv420p，60fps）。不开窗口、不取drawable、不截屏。
3. 1.x对照：同一驱动的`legacy`命令用产品`PhysicsWorld`（BalloonCore与1.2.2build16的修订`d9075a6`逐字相同）按同一场景脚本以60Hz `realElapsed`步进，直接渲染它自己的快照；显示区域左右边界在±0.8m，与2.x的墙同位，地面同为y=0。气球用`restoreBalloon`按资产关键帧的顶点均值质心放置，抓取用`grabBegin/grabMove/grabEnd`，移动用`dragBegin/dragMove/dragEnd`。2.x半幅与1.x半幅各960宽，ffmpeg `hstack`并排。
4. 快照推导核对：`legacy`命令在同一批1.x帧上比较上面的推导与1.x自己的λ和形态参数（`logs/render-legacy-*.log`）。腔：λ最大差0.0000至0.0008，形态参数在静置、落地、抓取、移动、叠放中最大差0.0003至0.0239，充放气过渡中为0.43（1.x取目标面积，几何滞后于目标）。喉道及其前后3个顶点：λ差3.6至4.9，这是有意的出入，1.x把喉道渲染成压力目标λ=sqrt(A_target/A_defl)约3.2，而2.x颈部几何伸长只有1.0至1.6；按渲染器着色器，λ在1至3.3之间基础不透明度都封顶为1，差别主要是2.x颈部没有高光（`smoothstep(1.35,3,λ)`）。

## 场景清单

2.x单独视频1280×720（一览1920×1024），对照视频1920×540（一览1920×512）。所有2.x视频的数据源提交为`32e8405`，求解状态全部completed（无停止、无拆分失败），CPU秒为记录时单线程实测。

|文件|场景与参数|时长|2.x CPU|说明与已知限制|
|---|---|---|---|---|
|`v2-drop.mp4`|round与notes标准态，最低点离地150mm自由下落，左右墙±0.8m|5s|5.9s|round结口先着地后倒向一侧，notes落地后直立；μ=0|
|`v2-throw.mp4`|round标准态静置地面，0.3s抓顶点，上提0.2m（0.4m/s）、左拖0.4m（0.5m/s）、右甩0.75m（1.5m/s），2.1s移动中松手|5s|3.8s|跟手、摆动、松手后飞向右墙再落地摇晃；μ=0|
|`v2-move.mp4`|notes标准态静置地面，0.3s以移动（质量加权质心）按在顶点，上提0.1m后1m/s右移0.8m，2.0s松手|4.5s|1.8s|移动中明显转向（风向标转向，Q62的朝向保持与低速阻尼尚未实施），松手后落地；μ=0|
|`v2-squeeze.mp4`|零重力，两只round标准态相距20mm，外侧顶点各抓住，0.2至0.7s相向各移60mm，保持到1.7s同时松手|4s|9.4s|接触面压平，松手后缓慢分开（决策275测得恢复系数约0.19，本视频未另行测量）；零重力是为沿用第二阶段挤压协议，无1.x对照|
|`v2-stack.mp4`|两只round标准态并排（间隔10mm）置于地面，第三只在其顶上方50mm居中，三只从t=0同在（延迟加入P3-C1未合入），左右墙±0.8m|5s|13.2s|μ=0下第三只楔入把下面两只推开，三只最终都落在地面，不形成叠放；1.x（有摩擦）叠住|
|`v2-inflate.mp4`|round从放气态关键帧起在地面上，fill 0.3至2.3s由0到0.5（标准），3.3至5.3s到1.0（极限），6.3至9.3s回到0，左右墙±0.8m|10.5s|8.4s|充气中球倒下并侧滑（μ=0），放气回到小尺寸；fill是面积目标的运动学斜坡，气体（P3-D1）未接入|
|`v2-lineup.mp4`|七形状标准态各自独立世界，最低点离地100mm下落，两行排布只为出图（上行地面画在0.8m）|4s|17.5s|七个形状全部落地无停止，round与rabbit-cookie倒向一侧；μ=0|
|`compare-drop.mp4`|同`v2-drop`，右半为1.x|5s|同上|1.x含默认摩擦（气球80、窗口60档）|
|`compare-throw.mp4`|同`v2-throw`，1.x用`grabBegin`抓顶点|5s|同上|同一光标脚本下2.x松手后飞得更高更远；1.x抓取为其自身弹簧与甩出规则|
|`compare-move.mp4`|同`v2-move`，1.x用`dragBegin`|4.5s|同上|2.x移动中的转角明显大于1.x|
|`compare-stack.mp4`|同`v2-stack`|5s|同上|1.x叠住、2.x滑开，差别主要来自摩擦|
|`compare-inflate.mp4`|同`v2-inflate`，1.x以气量0出生，0.3s标准充气、3.3s充到极限、6.3s完全放气，过渡时长设为2s、2s、3s|10.5s|同上|两边刻度不同：2.x显示fill（0放气、0.5标准、1极限），1.x显示气量相对标准的倍数（极限约4.7倍）；1.x按放气关键帧放置，出生时悬在空中后落下|
|`compare-lineup.mp4`|同`v2-lineup`，1.x每形状一个独立世界|4s|同上|各槽宽0.75m，互不接触|

`sequences/`为各场景清单（不含float32帧文件，帧文件由`record-v2.sh`重生，单线程确定），`logs/`为记录日志与1.x渲染日志（含推导核对行）。

## 如何重出

在仓库根目录：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/preview-2026-09-24/record-v2.sh
bash data/investigations/rehaul-2026-09/behavior-prototype/preview-2026-09-24/render.sh
```

`record-v2.sh`约3分钟（七个场景顺序单进程，`SOURCE_COMMIT`默认`32e8405`，可换成摩擦等合入后的提交；序列写到`$TMPDIR/bs-preview-2026-09-24/seq`，可用`SEQ_DIR`改）。`render.sh`首次需编译产品静态库与离屏驱动约5分钟（按`Sources`的树哈希缓存在`$TMPDIR/bs-preview-2026-09-24/product-<哈希>`），之后出全部视频约2分钟；输出默认写本目录，可用`OUT_DIR`改。只重出部分：`record-v2.sh stack inflate`，`render.sh stack --compare stack`（`--compare`之前为2.x单独视频，之后为对照）。

## 已知限制

- 2.x只含data原型到决策279为止的内容：无摩擦（μ=0，P3-A在审查修复中），无气体与介质（fill为面积目标斜坡），无层级、退避、窗口、连接与延迟加入；迎风阻力（BFD）与风向标转向的处理（Q62）也未实施，所以移动与甩出时的转向、迎风面几乎不凹陷都是当前原型的真实表现。
- 视频按模拟时间60fps回放，不反映求解耗时：单线程下两球落地约1.2倍实时，三只叠放约2.6倍，七只一览（七个独立世界）约4.4倍，远未实时（与决策278的性能结论一致）。
- 渲染用`BalloonRenderer`出厂默认（光照增益0.5、高光0.45、细分级2、4倍MSAA、`ColorPreset.defaults`颜色、水晶材质），不读需求方本机设置，不含图案叠加、窗口光照与选中描边；背景为纯色而非桌面。
- 2.x喉道的渲染λ取几何值，与1.x的压力目标λ不同（见管线第4条），产品接入时要定口径。
- 1.x对照只做了六个场景：1.x同时只有一个抓取，挤压场景没有1.x版本；1.x以60Hz `realElapsed`步进并含默认摩擦，2.x为120Hz每帧2子步；1.x充放气的过渡时长与2.x的fill斜坡只是对齐起止时刻，速度曲线不同。
- 放置：2.x按关键帧包围盒放置；1.x按关键帧顶点均值质心换算，`rescaleToGas`后的实际位置略有出入，放气态出生时悬空。
- 光标是按脚本画出的标记，不是实际输入设备；2.x的手目标每帧按P3-0斜坡铺开，1.x每帧发一次移动命令。
- 视频编码libx264，2.x单独视频crf 20、对照crf 25，单条不超过0.4MB，本目录合计约2.5MB。
- 渲染网格在注册资产时打印的「三角形三种扇心都无法避免翻转」是产品`BalloonRenderMesh`的既有日志，与本管线无关。
