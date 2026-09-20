# 水渲染任务包进展汇报（Opus）

## 状态：已合入main并出包1.2.2 build16，观感待需求方最终确认

需求方2026-09-20定案把本轨合入main并出包1.2.2。代码与证据已全部合入，测试全绿。水渲染的观感是主观要求，需求方尚未对第二轮之后的出图作最终确认，这一条继续挂着。

- 基线：`e58e28d`
- 合并：`claude/water-render-fix`五个提交经`--no-ff`合入main，无冲突（与main唯一重叠的是一张两边字节相同的参考图）
  - `31e11ab` 第一轮：深蓝遮盖球皮、满腔液面随机高速闪烁
  - `d1fadfa` 第二轮：按需求方2026-09-19补充指引，水下按球的厚度吸收、去掉水线亮带
  - `49fcdc7` 液面过渡带按需求方2026-09-20定案退回2 mm，并改正注释里一处没有证据的断言
  - `eb0bcc9`、`161b100` bunny与donut旋转观察的出图与实测留档
- 产品改动范围：只有`Sources/BalloonSpace/BalloonRenderer.swift`的片元着色器与新增`Tests/BalloonSpaceTests/LiquidSurfaceFieldTestRenderTests.swift`。`BalloonCore`、资产、物理参数、`WorldCommand`、`WorldSnapshot`、现有水命令与流动实现均未改，Core重构轨不受影响
- 调查留档：`data/investigations/liquid-surface-render-fix/`（两轮改前红与改后绿、前后出图、旋转出图、参考图读数与脚本、Core侧CSV与两支归档探针）
- 版本：`packaging/Info.plist`由1.2.1 build15改为1.2.2 build16

## 第一轮：已完成的部分

### 问题1，水的深蓝颜色遮盖原球皮颜色

片元着色器原来把水下底色`mix`到固定深蓝`(0.08, 0.37, 0.72)`、权重0.74到0.84，等于把球皮刷成一层蓝漆。改为按通道给透射率`exp(-(0.62, 0.20, 0.09)·path)`再乘到底色上，`path`按水面以下深度以3.5 cm的衰减长度饱和；界面窄亮带改为中性色，水下alpha按`mix(a, 1.0, 0.34)`抬升。色相留在球皮自己身上。

### 问题2，混合气液旋转或形变时的随机高速闪烁

不是z-fighting，也不是任何单一平面冲突。链条全部在现有代码里：

1. `SoftBalloon.liquidSurface`对满腔走`wetAreaTarget >= fullArea`分支，返回`level = hMax`
2. `SoftBalloon.liquidSurfaceWidth`在`level = hMax`上只在最高的那一个顶点取到交点，`hi <= lo`成立，返回0
3. `PhysicsWorld.liquidSurfaces`于是发出`waveLength = Float(max(0, 1e-3)) = 1e-3`，而同一条快照里的`waveAmplitude`上限仍是`0.25 × 液深`（`advanceLiquidSurfaces`里的`cap`），round约25 mm
4. 着色器直接代入这两个数，水线斜率`2πA/λ`达一百多，在一个像素宽度里上下穿越几十次
5. `1 - smoothstep(-0.002, 0.002, d)`按像素中心采这条线，得到逐像素花点；姿态或振幅每帧只动一点点，混叠结果就完全不同，观感即随机高速闪烁

修法：按Stokes破碎极限`A/λ = 1/7`夹住振幅。真实自由面陡到这个比值就碎了，不会更陡。退化波长下振幅自动趋近0、液面回到平的；腔宽量级的正常波长下这一步不生效。

### 证据

用真实`WorldCommand`把球充到标准态、各腔按8%、50%、92%换成液态水造出真正的混合气液，再抓取绕圈（旋转）与按压扫掠（形变），逐帧记录每腔液面快照。donut六腔3264行：

- 1915行（58.7%）的`waveLength`落在`1e-3`下限上，其中1914行正好是0.001
- 命中下限集中在充填比例两端：接近满的腔命中率72%到93%，接近空的85%到93%，中间充填的两腔只有6%到8%
- 接近满的下限行（`fillFraction ≥ 0.999`，900行）：`|振幅|`中位数0.0363 m、最大0.0392 m，`|振幅|/波长`中位数36.3、最大39.2，相邻帧振幅**每一对都翻号**（382/382、33/33、469/469）
- 接近空的下限行波长同样退化，但振幅随`0.25 × 液深`一起塌到2.5e-5 m量级，渲染上无害

round单腔那一轮未被驱动到充填两端，未覆盖其边界行为。

### 测试

新增6项App渲染测试`Tests/BalloonSpaceTests/LiquidSurfaceFieldTestRenderTests.swift`，全部在生产离屏入口`BalloonRenderer.render(texture:balloons:windows:origin:sizeMeters:)`上量，不另造渲染路径。改前4红改后全绿：

| 测试 | 量什么 | 改前 | 改后 |
|---|---|---|---|
| testSubmergedSkinKeepsItsOwnHue | 绿球水下探针的最强通道 | r=0.13 g=0.46 b=0.69，蓝最强 | 绿最强 |
| testSubmergedSkinStaysDistinguishableFromDrySkin | 水下与水上的色距 | 通过 | 通过 |
| testFullChamberSurfaceDoesNotDitherAcrossPixels | 孤立单像素尖点数 | 干球2，带水1685 | 回到干球量级 |
| testFullChamberSurfaceIsStableUnderSmallRotation | 每帧转0.4°的帧间大幅变色像素 | 不带水692，带水1830 | 不带水量级 |
| testFullChamberSurfaceIsStableUnderAmplitudeChange | 姿态不动、只变振幅的帧间大幅变色像素 | 3037 | 低于200 |
| testFieldTestCasesOffscreenReview | 出图供人工审阅 | 出图 | 出图 |

第二条的作用是防止第一条被「干脆不画水」通过。第四条与「同样转但没有水」的基线相比，转动本身的轮廓位移不计入。既有`LiquidSurfaceRenderTests`等45项全部通过。Core未改，未重跑A到E与物理参考表。

### 文件边界

只改了`Sources/BalloonSpace/BalloonRenderer.swift`（28增6删，全在片元着色器水的那一段，外加一行`float a`的提前声明）与新增App测试及调查留档。`BalloonCore`、资产、物理参数、`WorldCommand`、`WorldSnapshot`、现有水命令与流动实现均未改。

为取Core证据写的探针未留在`Tests/BalloonCoreTests/`，连同CSV一起归档在调查目录`core-evidence/`，要重跑按`core-probe-run.md`复制回去即可。理由是它读Core内部状态，不属于本任务包的文件边界，也不应让即将重构Core的一方多背一个32秒的测试。

## 第二轮：需求方2026-09-19补充指引（已实施）

### 指引原话要点

1. 水在气球中的部分（水线以下）会稍暗一些，明度也会有差异。
2. **实际上水线是不可见的。**
3. 因此渲染需要比现在的处理更复杂。
4. 一张图不够用可以自行搜索更多图片。

参考图`data/investigations/liquid-surface-render-fix/user-input/water-balloon-appearance-2026-09-19.png`是一只装满水的大扁球平摊在地上俯视。另做过一轮「部分充水的气球」图片检索，返回的多是带水印的库存照与示意图，没有可用于定量的干净样本，未采用。

### 参考图的量化读数

沿球体水平中线等距取16点（脚本与输出同目录）：边缘薄处`x = 31`为R198 G218 B242、V242、S0.18；最厚处`x = 163`为R93 G155 B204、V204、S0.54。

1. **明暗跟着球的厚度走，不跟着液面高度走。** 这只球是满的、平摊的，没有液面高度可言，却有完整的径向梯度。
2. **整条横切上没有任何可指认的水线**，没有界面亮带，也没有局部极值。
3. 薄处与厚处的球皮本色相同，通道值相除即得水的透射率：R为0.470、G为0.711、B为0.843，负对数得吸收系数`(0.755, 0.341, 0.171)`。明度只降17%，饱和度升三倍，颜色变浓才是主要的可辨识信号。

### 与第一轮的三处差距

1. 仍画了一道界面窄亮带。
2. 吸收由液面以下垂直深度驱动，梯度方向永远平行于液面。量下来同一液面深度处，厚处与薄处的亮度比是0.8044与0.8050，几乎完全相同，与参考图的径向梯度相反。
3. 吸收系数比6.9 : 2.2 : 1，偏离实测的4.4 : 2.0 : 1。

### 修改

1. 删掉`line`项。
2. 光程改为厚度驱动：光程是视线穿过水的长度，即该处球体的前后厚度（水在该高度填满整个截面，所以光程与它在液面下多深无关）。厚度用现成的伪法线z，不另算。
3. 系数按参考图重标为`(0.755, 0.341, 0.171)`。
4. 液面两侧的过渡带定为2 mm。曾按「乳胶球皮半透、皮下几毫米内看过去都是糊的」取到8 mm，需求方2026-09-20定案「无需大幅化开，用很小的模糊值」，退回2 mm，约两三个像素。

### 第二轮红绿

| 测试 | 量什么 | 改前 | 改后 |
|---|---|---|---|
| testSubmergedShadingFollowsBalloonThicknessNotSurfaceDepth | 同一液面深度下厚处与薄处的水前水后亮度比 | 厚0.8044、薄0.8050，无差别 | 厚处明显更低 |
| testWaterLineIsNotVisibleAsALine | 半水位时比干球更亮的像素数 | 4757个，最大变亮0.091 | 低于20个 |

第二条的判据值得说明。「没有线」不能靠扫亮度剖面找局部极值：水下整片本来就更暗，液面两侧是一道单调的台阶，极值判据会把台阶也算进去；而一条一像素宽的亮带又常常夹在台阶的暗侧，绝对亮度并不出挑，实测这条路只能把最大局部极值从0.0051压到0.0037，分辨不开。改用物理上无歧义的判据：吸收是乘一个小于1的透射率，**水只可能把球皮变暗**，任何界面亮带都必然让某些像素比同一位置的干球更亮。这条与液面朝向、形状、取景都无关。

第一轮的6项在第二轮实现下继续全绿，连同既有`LiquidSurfaceRenderTests`等共61项全部通过。

### 第二轮未覆盖的边界

- 2 mm过渡带是观感取值，没有实测标定，改这一个数即可。它与闪烁无关：半水位球每帧转0.4°的探针在半宽0.2 mm、1 mm、2 mm、4 mm四档上量到的水线净增翻新像素都是0（带水692、不带水692）。本轮修掉的闪烁来自驻波陡度，不是来自过渡带宽度。曾在代码注释里把2 mm写成「防闪烁的下限」，该说法没有证据支撑，已改正。
- 部分充水的定量样本没有找到。部分充水时水下光程仍等于该处前后厚度，与满球同一口径，模型通用，但这一点是推理不是实测。
- 吸收系数在不同球皮本色下的观感没有逐色核对，只在鲜绿与`ice`上看过。

## 需求方2026-09-20第二次补充：bunny耳朵颈部不着水与腔间流动

需求方指出bunny预览里水未进入颈部与耳朵，要求旋转各形态的bunny与donut观察水能否顺利无阻碍地在各腔体之间流动。出图与数据在worktree的`data/investigations/liquid-surface-render-fix/rotation-review/`与`core-evidence/`。

### 结论一：bunny的耳朵与颈部根本不是腔，不是渲染缺陷也不是流动受阻

`Resources/meshes/bunny.balloonmesh`：bunny只有**1个腔**`c1`（标准态y从-0.472到-0.185，下半的身体），**3个喉道**`t0`（右耳，21个顶点）、`t1`（左耳，20个顶点）、`nozzle`（底部结口）。整只球y从-0.479到-0.048，两只耳朵占了球高的上三成。对照：donut有6个腔`s0`到`s5`加1个喉道，rabbit-cookie有1个腔加2个喉道。

三处规定彼此一致地让水进不去喉道：

1. 资产：耳朵是喉道，不是腔。
2. 物理：开发指引3.2第3条「喉道区不记气体、不施加面积约束」；`PhysicsWorld.liquidSurfaces`按`where !region.isThroat`跳过喉道。
3. 渲染：`BalloonRenderer.liquidRegionTexture`只按`asset.chambers`建掩码，喉道恒为无腔；既有测试`testLiquidMaskLeavesDonutHoleAndBunnyThroatUnpainted`明确锁定「bunny喉道不属于c1，满水也不能被邻腔染蓝」。

出图`bunny-rot180.png`把球转到耳朵朝下：两只耳朵已是整只球最低的部位，却完全没有水，水在耳根齐齐截断。

要让水进耳朵与颈部，必须改资产（把耳朵升级为腔）或改Core（让喉道承载液体），两者都在本任务包边界外，交回编排者。注意`GasNetwork.liquidFlowBetweenChambers`的注释里已经写着「『水始终落在最下方』只在单腔内成立：朝上的附肢腔里那份水下不来」，说明附肢腔的问题Core已经考虑过，但前提是附肢得是腔。

### 结论二：donut六腔之间的水流动顺利、无阻碍

腔间液体输运存在且默认开：`GasNetwork.liquidFlowBetweenChambers`为`true`，`transferLiquid(dt:env:)`按液面高度差走托里拆利口径经喉道截面转移，每子步在第6.5步调用；donut六扇区按「共享至少两个顶点」判为直接相邻并成环连通，导通率取十倍口径。

把水全部放进最高的腔再绕圈旋转，快慢两档实测：总液量542与1262帧逐帧不变（相对漂移2.4e-15）；水载入后第一帧就开始外流，纯静置2 s后起始腔精确归零、全部落到当时最低的两腔、途经腔无残留；六腔高度与液量的横截面相关系数-0.83到-0.90，逐腔时序滞后0到1帧。渲染侧出图也显示水位横穿六个扇区连续无缝。

### 结论三：单点抓取转不动一只装水的donut（不属于渲染边界）

探针记下抓取点相对实时重心的解缠角：绕圈拖拽只能把球转过115.8°（快档）到180.6°（慢档），松手净转角约0°。六分之一水量的对照摆幅几乎一样，所以不主要是水重。成因在抓取模型：`PhysicsWorld.grabBodyShare`为0.6（六成抓取力走整体平移而非力矩）、`grabMaxForce`为2 N、`grabMaxForceWeightMultiple`为1.0（上限压在球自重附近），加上水沉底后的单摆回复力矩。慢拖比快拖转得多，说明受限的是力矩权限而不是液体响应。交回编排者。

### 顺带核对过的一处渲染侧风险（结论：没有问题）

`LiquidSurfaceSnapshot.region`取自`SoftBalloon.regions`的下标，`liquidRegionTexture`的编号取自`asset.chambers`的次序，两者不一致就会串腔。`MeshInstantiation.makeRegions`先`append`全部腔再`append`全部喉道，腔的下标与`asset.chambers`逐一对应，没有问题。但登记一条已知限制：`liquidOrigins[6]`与`chambers.prefix(6)`的上限是6，donut正好用满，**再多一个腔会被静默丢掉**。

## 交回编排者的事项（不属于本渲染边界）

- `advanceLiquidSurfaces`在退化波长下`ω₂ ≈ 248 rad/s`，对`dt = 1/60 s`有`ω₂·dt ≈ 4.1`，半隐式欧拉在该区间不稳定，振幅每帧在正负`cap`之间railing并翻号。渲染侧的陡度上限已让它不可见，但Core里的数值仍在振。属物理边界，本轮未改。
- 「混合气液状态下部分腔没有水」属液量分配，不在渲染边界内，未处理。
- EDR渲染目标（`patternC.w`非0）下水下alpha抬升未单独出图核对，逻辑与SDR同一条。
