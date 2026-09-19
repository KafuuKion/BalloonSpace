# 水渲染任务包进展汇报（Opus）

## 状态：暂未完成

第一轮两项问题已修好并本地提交，但需求方2026-09-19在本会话补充了新的观感指引，水下着色需要比当前实现更复杂的模型。新指引尚未实施，本任务包**不视为完成**。完成后由本文件更新状态。

- 基线：`e58e28d`
- 工作分支：`claude/water-render-fix`，提交`31e11ab`，仅本地，未push
- worktree：`/private/tmp/claude-504/-Users-kion-ct-Documents-Dev-BalloonSpace/3f4ad789-c610-42eb-8264-f99a8fc29643/scratchpad/water-render`
- 调查留档：该worktree内`data/investigations/liquid-surface-render-fix/`（改前红、改后绿、前后出图、Core侧CSV与探针）
- 需求方新补充的参考图已复制到主仓库`data/investigations/liquid-surface-render-fix/user-input/water-balloon-appearance-2026-09-19.png`，原图未修改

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

## 需求方2026-09-19新指引（本任务包尚未实施）

原话要点：

1. 水在气球中的部分（水线以下）会稍暗一些，明度也会有差异。
2. **实际上水线是不可见的。**
3. 因此渲染需要比现在的处理更复杂。
4. 如果一张参考图不够用，可以自行搜索更多图片。

参考图见`data/investigations/liquid-surface-render-fix/user-input/water-balloon-appearance-2026-09-19.png`：一只装水的大扁球平摊在地上俯视，接着一根水管。图中可读到的特征是有水的整片呈连续的明度梯度，中央厚处更暗更沉、边缘薄处接近球皮本色，而且找不到任何一条可指认的水线或界面亮带。

### 与当前实现的差距

第一轮的实现有两处与新指引不符：

1. 仍然画了一道界面窄亮带（`line`项，`base += float3(0.20, 0.30, 0.34) * line * 0.30`）。按新指引水线不可见，这一项应当去掉。
2. 变暗的梯度由`depthBelow`驱动，即液面以下的**垂直深度**，梯度方向永远平行于液面。参考图显示的梯度跟着球自己的**厚度**走（中央厚处暗、边缘薄处淡），与液面高度无关。

### 下一轮的实施方向（本方读图后的判断，尚未验证）

把水下着色从「按液面以下深度染色」改成「按视线方向穿过水的光程染色」：某像素的水层厚度约等于该处球皮的局部厚度乘以该处是否在液面以下，球皮局部厚度可由现成的伪法线`n.z`与`in.boundary`得到（轮廓处趋0、中央最大）。吸收按这个光程做Beer-Lambert，于是中央厚处自然更暗更冷、轮廓薄处接近本色，液面附近因为厚度连续而不会出现界面。同时删掉`line`项，并把液面处的过渡做软，使水线不可辨。

这一方向需要先补更多真实参考图再定参数，并按同样口径补红绿证据（新增一条「水线不可见」的量化测试：沿液面法向扫描亮度，不得出现局部极值带）。当前实现的`transmit`系数与3.5 cm衰减长度都会随之重标，不作为既定值。

## 交回编排者的事项（不属于本渲染边界）

- `advanceLiquidSurfaces`在退化波长下`ω₂ ≈ 248 rad/s`，对`dt = 1/60 s`有`ω₂·dt ≈ 4.1`，半隐式欧拉在该区间不稳定，振幅每帧在正负`cap`之间railing并翻号。渲染侧的陡度上限已让它不可见，但Core里的数值仍在振。属物理边界，本轮未改。
- 「混合气液状态下部分腔没有水」属液量分配，不在渲染边界内，未处理。
- EDR渲染目标（`patternC.w`非0）下水下alpha抬升未单独出图核对，逻辑与SDR同一条。
