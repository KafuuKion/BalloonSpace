# 1.2.1现场两项水渲染问题的定位与修复

## 范围与基线

对象是1.2.1 build15用户验收登记的两项渲染问题（`data/investigations/1.2.1-field-test/README.md`）：水的深蓝颜色遮盖原球皮颜色，以及混合气液旋转或形变时的随机高速闪烁。工作基线为`e58e28d`，独立worktree，分支`claude/water-render-fix`。只改`Sources/BalloonSpace/BalloonRenderer.swift`的片元着色器与新增App测试，未改`BalloonCore`、资产、物理参数、WorldCommand、WorldSnapshot、水命令与流动实现。

## 复现

复现在生产离屏渲染入口`BalloonRenderer.render(texture:balloons:windows:origin:sizeMeters:)`上做，不另造渲染路径。输入用现场截图里的鲜绿球皮（0.42, 0.93, 0.52）与`round`冻结快照。

`before/`与`after/`各三张图，分别是干球、半水位、满腔液面。`before/round-full-chamber.png`与用户图2、图4一致：绿球皮被整片换成深蓝，水线附近是一条逐像素花点带。

## 闪烁的定位

不是z-fighting，也不是任何单一平面冲突。链条全部在现有代码里，可逐处核对：

1. `SoftBalloon.liquidSurface`对满腔走`wetAreaTarget >= fullArea`分支，直接返回`level = hMax`。
2. `SoftBalloon.liquidSurfaceWidth`在`level = hMax`上只在最高的那一个顶点取到交点，`hi <= lo`成立，返回0。
3. `PhysicsWorld.liquidSurfaces`于是发出`waveLength = Float(max(0, 1e-3)) = 1e-3`，而同一条快照里的`waveAmplitude = region.surfaceWave`上限是`0.25 × 液深`（`advanceLiquidSurfaces`里的`cap`），`round`约25 mm。
4. 片元着色器直接用这两个数：`d = dot(p - o, n) - A·cos(2π·s/λ)`。`2πA/λ`此时约为160，水线在一个像素宽度里上下穿越几十次。
5. `1 - smoothstep(-0.002, 0.002, d)`按像素中心采这条线，得到逐像素花点；姿态或振幅每帧只动一点点，混叠结果就完全不同，观感是随机高速闪烁。

另外`advanceLiquidSurfaces`在退化波长下的`ω₂ ≈ 248 rad/s`，对`dt = 1/60 s`有`ω₂·dt ≈ 4.1`，半隐式欧拉在这个区间不稳定，振幅每帧在正负`cap`之间来回railing，给闪烁又添一层。这一条属于Core，本轮不改，登记回编排者。

## Core侧的真实证据

上面第1到第3步不是推演，是量出来的。`core-evidence/`里的探针用真实`WorldCommand`把球充到标准态，把各腔按8%、50%、92%换成液态水造出真正的混合气液，然后抓取绕圈（旋转）、按压扫掠（形变）、再绕圈、松手、自由沉降，逐帧记下每腔的液面快照。探针只读，归档说明见`core-evidence/core-probe-run.md`。

donut六腔3264行：

- 1915行（58.7%）的`waveLength`落在1e-3下限上，其中1914行正好是0.001。
- 命中下限强烈集中在充填比例的两端：目标接近满的腔命中率72%到93%，目标接近空的腔85%到93%，中间充填的两腔只有6%到8%。
- **接近满的下限行（fillFraction ≥ 0.999，900行）**：`|振幅|`中位数0.0363 m、最大0.0392 m，`|振幅|/波长`中位数36.3、最大39.2。逐腔看相邻帧，振幅**每一对都翻号**（382/382、33/33、469/469），帧间`|Δ振幅|`约0.046到0.078 m。这正是预测的亚波长梳状水线：波长钉在下限，振幅在上限附近逐帧反号。
- 接近空的下限行（1015行）波长同样退化，但振幅随`0.25 × 液深`一起塌到2.5e-5 m量级，`|振幅|/波长`中位数0.025，渲染上无害。
- 没有「下限波长配中等振幅」的第三类，1915行干净地分成上面两群。

round单腔544行在这一轮没有被驱动到充填两端，波长0.200到0.321 m，`|振幅|/波长`最大0.056，未出现该模式；这不是反例，只是未覆盖到边界。球的世界尺寸：round约0.352 m × 0.295 m，donut约0.319 m × 0.312 m。

## 量化红绿

测试在`Tests/BalloonSpaceTests/LiquidSurfaceFieldTestRenderTests.swift`，六项，红绿原始输出见`before-red.txt`与`after-green.txt`。

| 测试 | 量什么 | 改前 | 改后 |
|---|---|---|---|
| testSubmergedSkinKeepsItsOwnHue | 绿球水下探针的最强通道 | r=0.13 g=0.46 b=0.69，蓝最强 | 绿最强 |
| testSubmergedSkinStaysDistinguishableFromDrySkin | 水下与水上的色距 | 通过 | 通过 |
| testFullChamberSurfaceDoesNotDitherAcrossPixels | 孤立单像素尖点数 | 干球2，带水1685 | 回到干球量级 |
| testFullChamberSurfaceIsStableUnderSmallRotation | 每帧转0.4°的帧间大幅变色像素 | 不带水692，带水1830 | 不带水量级 |
| testFullChamberSurfaceIsStableUnderAmplitudeChange | 姿态不动、只变振幅的帧间大幅变色像素 | 3037 | 低于200 |
| testFieldTestCasesOffscreenReview | 出图供人工审阅 | 出图 | 出图 |

第二条是防止第一条被「干脆不画水」通过。第四条与「同样转但没有水」的基线相比，转动本身的轮廓位移不计入。

## 修改

片元着色器里水的那一段，两处：

一是**驻波陡度上限**。真实自由面陡到`A/λ ≈ 1/7`（Stokes破碎极限）就碎了，不会更陡，按这个比值夹住振幅。退化波长下振幅自动趋近0、液面回到平的；腔宽量级的正常波长下这一步不生效，既有测试用的`A = 0.006`、`λ = 0.1`远在限内，输出不变。

二是**水下不换球皮的颜色**。原来是`mix(base, float3(0.08, 0.37, 0.72), 0.74到0.84)`，等于把球皮刷成蓝漆。改成按通道给透射率再乘到底色上：`exp(-float3(0.62, 0.20, 0.09) · path)`，红先被吃掉，色相留在球皮自己身上；`path`按水面以下深度以3.5 cm的衰减长度饱和，水浅处到水深处有一道连续梯度。界面那道窄亮带改为中性色不再往蓝里推，水下`alpha`按`mix(a, 1.0, 0.34)`抬一点（水比空气挡光，完全不动色相）。

水量仍然只由Core的每腔液面驱动，没有任何「整球均匀填水」的伪造：腔没有水时`liquid.w`为0，这一段整段不走。

## 未覆盖的边界

- `advanceLiquidSurfaces`在退化波长下的振子不稳定属于Core，本轮未改。渲染侧的陡度上限已经让它不可见，但Core里的数值仍在railing。
- 「混合气液状态下部分腔没有水」是用户登记的水模型问题，属于液量分配，不在渲染边界内，未处理。
- EDR渲染目标（`patternC.w`非0）下水下`alpha`抬升未单独出图核对，逻辑与SDR同一条。
