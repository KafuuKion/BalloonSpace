# 线程 wetrigid：柔软度 0 ＋ 含水的球每帧被拒（接手指引 11.2）

分支 `claude/2d-wetrigid`（worktree `data/worktrees/wetrigid`，基于 `a3bfac88`），已推到 origin。主线程审阅后摘取合入 `claude/2d-continuation`；本线程不碰该分支。

## 目标

- 接手指引第 7 节末尾的疑似严重缺陷：柔软度设为 0 时，含水的球从刚性模式的第一帧起被拒帧，App 约 3 s 后失败。
- 按 11.2：先复现；属实就按推荐修法修（含水区域不冻结，判湿条件与 `resolveSelectedDryTarget` 选 `resolveSharedWetTarget` 的条件相同，不另写一套）；干球必须逐位不变。

## 提交

| 提交 | 内容 |
|---|---|
| `59bc243c` | 修复本体（2 个源文件 +20/−6 行）＋新测试文件 `Tests/BalloonCoreTests/WetRigidTests.swift` |
| `89f0fd5c` | 仅测试：打印干 Treble 冻结面积与其试算域 |
| `43ce6eec` | 仅测试：放空的球进刚性（已知问题）；App 恢复路径诊断改为共用辅助函数 |
| 本文件 | 接手说明 |

## 复现（修前，`a3bfac88`）

- 路线：`WaterPuffReproTests.grabRouteWorld(族)` ＋ `waterPuff`（一次 App 注水，60 帧），再 `.applySettings`（柔软度 0）。
- 柔软度 0 是**立即生效**的（`EnvironmentTransition` 对 0 直接 snap，不走 0.5 s 过渡），所以第一帧 +0 就是刚性帧。
- 结果：**7 个族全部在 +0 帧被拒**，`lastRefusal` 相位 `gas_update`，原因 `invalidStock`。
- 已经刚性的干球再注水：6 个族同样在注水那一帧被拒（`gas_update`，`invalidStock`）；Treble 在注水前就被拒（见「未完 1」）。
- 原因与第 7 节读码一致：`SoftBalloon.updateWorldFreeze` 在帧首给所有非喉道腔设 `frozenArea`；湿腔目标 `Region.resolveSharedWetTarget` 的入口要求 `frozenArea == nil`，否则抛 `invalidStock`。

## 设计

- `Region.sharedWetTargetCavity(moles:)`（`RegionSelectedDryReference.swift`）：把 `resolveSelectedDryTarget` 里原有的判断 `if let wet=selectedWetCavity, n != 0 || wet.stock.volume.value != 0` 原样提成函数，`resolveSelectedDryTarget` 改为调用它。纯重构，语义不变。
- `SoftBalloon.updateWorldFreeze`：刚性时，若 `r.sharedWetTargetCavity(moles: r.moles) != nil`，`frozenArea` 置 nil（不冻结）；否则照旧冻结。这样也覆盖「刚性中注水」：干腔先被冻结，注水命令在帧首之前装上湿腔，同一帧的帧首就解冻。
- `nextFrameFrozenArea`（帧末刚性试算 `selectedDryAreaCollapsed(rigid:…)` 用）：同一条件下返回 nil，与下一帧 `updateWorldFreeze` 的结果一致，湿腔走数值面积检查。
- 湿腔在刚性模式下：面积不固定，由湿腔自己的体积与压力模型（气、水、排开体积）决定；刚性仍把形状匹配 β 设为 1、张力系数设为 1。
- 规则对所有族相同，不加力，不按族分支。

## 为什么干球逐位不变

- 干腔 `selectedWetCavity == nil`，`sharedWetTargetCavity` 返回 nil，三处都走原来的分支。
- 非刚性时 `nextFrameFrozenArea` 对湿腔原本就返回 nil，新增的提前返回结果相同。
- 证据：
  - ident-g `wetrigid`：`p-a3bfac88` 对 `p-wetfix1`（`59bc243c` 的源码）**ALL IDENTICAL**，四个顶点哈希也等于脚本里的默认常数（many3 `94115aa5c70af7a6`、many10 `89d2431b9b0ad03b`、many20 `2a8484c6ed9556b3`、knob20 `055167a925368e57`）。
  - ident-g 的场景没有柔软度 0，所以另加了干球刚性对照 `dryBalloonFreezesAndReleasesAsBefore`：同一路线进刚性、再回到柔软度 50，打印位置、面积与冻结面积的位级指纹。修前、修后 6 个族的两组指纹完全相同（Treble 修前修后都被拒，见「未完 1」）：

| 族 | 刚性 | 释放后 |
|---|---|---|
| round | 51effc27ae94efda | 3bab8e1a0f8b7949 |
| heart | 36f60a234256254c | 8995495172e13497 |
| donut | 5750ab779883fe6f | 5640d743cebff0e8 |
| bunny | be968f899da5e7ca | fb0c68b16d0a0176 |
| notes | daaa3d5a41c2d7cf | c3450a126d661973 |
| rabbit-cookie | 569ba31cb0df562d | 8a6a3043e7a1117a |

- 改动只在「刚性＋湿腔」路径上，所以没有跑 feelknobs（手感场景都是柔软度 50、无水）。

## 结果（release，`--filter`）

- `WetRigidTests`（43ce6eec）：7 个测试全部通过，18 个已知问题，无失败。
  - `waterBalloonGoesRigidWithoutRefusal`（7 族）：注水后进刚性共 61 帧，再回柔软度 50 共 61 帧，无拒帧。湿腔不冻结；刚性的后 30 帧内湿腔面积最大漂移 0.134 %（round），其余族 ≤ 0.012 %；水量不变（0.00077112 m³）。一只干 Round 作见证，证明确实进入并离开了刚性。
  - `waterPuffIntoARigidBalloonWithoutRefusal`（7 族）：刚性中注水，6 族无拒帧、水量 0.00077112 m³；Treble 为已知问题（注水前就被拒）。
  - `dryBalloonFreezesAndReleasesAsBefore`（7 族）：见上表；Treble 为已知问题。
  - `wet/dryEmptiedBodyTakesWaterWhileRigid`（各 7 族）、两个 App 恢复路径诊断：都是已知问题，见「未完」。
- `RigidFrameEndTests`：2 项通过。
- `FixedSceneFrameTests` 在 `Tests/BalloonWorld2Tests`，该目标不编译，未跑。
- 日志：`$TMPDIR/balloonspace-claude/wetrigid/tests-prefix-a3bfac88.log`（修前）、`tests-final.log`、`tests-final2.log`；ident-g 输出 `ident-wetfix1.txt`；冻结探针 `frozen/p-a3bfac88`、`frozen/p-wetfix1`。都在 tmp，结论已写在这里。

## 合入步骤（主线程）

1. `git cherry-pick 59bc243c 89f0fd5c 43ce6eec <本文件的提交>`。
2. 构建并冻结探针，`ident-g.sh` 对最近基线，判据 ALL IDENTICAL。
3. `run_release_tests.sh --filter 'WetRigidTests|RigidFrameEndTests'`，判据：无失败（已知问题 18 个）。
4. HANDOFF 记一条；接手指引第 7 节末尾与 11.2 改为「已修」，并登记下面两个新缺陷。

## 未完与风险

**未完 1（新发现，严重，干路径，未修）：干 Treble 进刚性每帧被拒。**
- 同一路线（无水），Treble 在第一个刚性帧被拒：`gas_update`，`refused("outside actual-edge trial domain/foreign snapshot")`。修前就有，本线程没改。
- 数字：冻结的面积是腔的当前面积 0.0729823 m²，而这个姿态的试算域上限（`strictUpperArea`，由「边长不超过上限」推出）只有 0.0704285 m²，即有一条边比上限长约 1.8 %。`evaluateTrial` 因此拒绝。
- App 恢复路径上 4 s 内 240/240 帧被丢（结果 `alt_refused_again`），即 App 约 3 s 后失败。
- 测试：`dryTrebleGoesRigidOnTheAppRecoveryRoute`，以及上面两项测试里 Treble 的已知问题。

**未完 2（新发现，严重，干路径，未修）：放空的球进刚性每帧被拒，7 族都有。**
- 完全放空（无气、无水）后设柔软度 0：第一帧被拒，`gas_update`，round/heart/bunny/notes/rabbit-cookie 为 `shapeOutsideDomain`，donut/treble 为 `refused("no admissible trial domain")`。与有没有水无关：保留着空湿腔的球按同一条件走干的零存量目标，所以同样被冻结、同样被拒。
- 数字（Round）：冻结面积 0.0049878 m² 低于参考的放空面积 0.0050200 m²（`evaluateTrial` 与形状坐标 `dryCoordinate` 都要求不低于它；`shapeOutsideDomain` 有多个抛出点，具体是哪一处未查）。App 恢复路径 240/240 帧被丢。
- 测试：`wet/dryEmptiedBodyTakesWaterWhileRigid`、`emptiedRoundGoesRigidOnTheAppRecoveryRoute`（已知问题）。

**未完 1、2 的共同点与建议（未试）**：`updateWorldFreeze` 冻结的 `r.area` 落在参考在该姿态的可用区间 [`deflatedArea.hi`, `strictUpperArea`] 之外。一个候选修法是冻结时把面积夹进这个区间：区间内的情况（现在能用的全部情况）逐位不变，只改变现在每帧被拒的情况。但夹完后形状会向夹后的面积收（Treble 约 −3.5 %），帧末刚性试算（`nextFrameFrozenArea`）也要同样夹，而且之后姿态变了区间也会变。这是干刚性路径的物理改动，需要单独立项、写复现测试、跑 ident-g 与 feelknobs，不属于 11.2。若一时修不了，产品侧可考虑在这两种情况下拒绝柔软度 0（产品取舍，先问用户）。

**风险**
- 湿腔在刚性模式下不是「面积冻结」，而是跟随张力系数 1 下的湿平衡。默认柔软度 50 时张力系数本来就是 1（`SoftnessMapping.tensionScale(50) = 1`），进刚性时目标不变；从别的柔软度直接切到 0 时，张力系数一下变成 1，湿球的面积会向新的平衡移动，而干球保持冻结。11.2 认可这种处理（湿腔有自己的体积与压力模型，刚性只要求不额外变形）；如用户要求湿球也「定形」，需要另写固定面积的湿目标（第 7 节说过，不简单）。
- 未测：刚性＋湿球被抓取、被窗口压、刚性中放水。
- `sharedWetTargetCavity` 用帧首的 `r.moles` 判断；空湿腔在帧内才有存量进来（未完 2 的路线）时，那一帧仍是冻结的。未完 2 修好之前看不到这一步，修好后要用 `wetEmptiedBodyTakesWaterWhileRigid` 确认。

## 死路

- 无。推荐修法一次成功；未完 1、2 只做了复现和读数，没有尝试修。
