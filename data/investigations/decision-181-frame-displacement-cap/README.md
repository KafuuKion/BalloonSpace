# 决策181「单帧位移上限」：实施与原始数据（2026-09-17 夜间）

分支 main，起点 `147b7a1`。所有数字本机实测，`swiftc -O` 合并单文件（`scripts/dev/amalgamate.py`）或 `swift test`。
推测与实测在本文里分节标注。

## 0. 一句话

单帧质心位移上限落在 `PhysicsWorld.clampFrameDisplacement()`（`Sources/BalloonCore/PhysicsWorld.swift:737`），
帧末调用于 `endFrame`（`PhysicsWorld.swift:2083`），上限 `PhysicsSettings.maxFrameDisplacement`
（`Sources/BalloonCore/PhysicsSettings.swift:176`，默认 0.040 m/帧）。
**作用域不是决策181 原文的全局兜底，而是「退避中的限速窗口 + 刚进普通层的 0.35 秒」**，理由见第 2 节的实测表。

## 1. 复现与测量工具

`scripts/dev/band_main.swift` 新增 `--dispcap` 模式（可加 `--scene <名>` 只跑一个场景，`--verbose` 打退避状态）。
场景：`fall`（自由落体与落地弹跳）、`throw`（抛掷，握住期与松手后分开计）、`drag`（拖动跟随）、
`retreat`（横带95% 的退避与返回）、`teleport`（决策169 的构造）、`throwtest`（`press_main --throwtest` 的同一条序列，
用来查这道闸有没有碰到抛掷，会打印夹住记录）。

```
python3 scripts/dev/amalgamate.py --harness scripts/dev/band_main.swift -o /tmp/band.swift
swiftc -O /tmp/band.swift -o /tmp/band && /tmp/band --dispcap
```

参考试验 A 到 E 的单帧位移**无法从仓库内探针量到**（`ReferenceExperiments` 直接调 `SoftBalloon.substep`，
不经 `PhysicsWorld`，而 `ReferenceExperiments.swift` 不在本次可改文件之列）。
量法：`git archive HEAD` 到临时快照，在**快照副本**的 `SoftBalloon.substep` 上加一个每 4 子步一帧的峰值记录，
另写一个临时 harness 逐试验 `diagReset()` 后跑。仓库不受影响，那份快照与补丁只存在于 scratchpad。

## 2. 合法运动的单帧质心位移峰值（实测，决定作用域的那张表）

一帧 = 1/60 s。「等效」列 = 峰值 × 60。

| 场景 | 峰值 mm/帧 | 等效 m/s | 备注 |
|---|---|---|---|
| 参考试验 A（28次充气） | 0.0002 | 0.00001 | |
| 参考试验 B（双腔顺序充气） | 0.6756 | 0.0405 | |
| 参考试验 C（墙挤压） | 2.1308 | 0.1278 | A到E 里最大的一个 |
| 参考试验 D（环境气压阶跃） | 0.0005 | 0.00003 | |
| 参考试验 E（形态过渡） | 1.5200 | 0.0912 | |
| 自由落体（真实屏幕2.317×1.506、默认设置） | **13.3** | 0.80 | 全程最大质心速度0.79 m/s |
| 落地弹跳（触地后1200帧） | **12.4** | 0.75 | |
| 抛掷 光标1 m/s：握住期 / 松手后 | 19.2 / 17.7 | 1.15 / 1.06 | 松手瞬间质心速度1.08 m/s |
| 抛掷 光标3 m/s：握住期 / 松手后 | **49.1 / 43.6** | 2.95 / 2.61 | 松手瞬间2.67 m/s |
| 抛掷 光标6 m/s：握住期 / 松手后 | **100.4 / 82.9** | 6.03 / 4.97 | 松手瞬间5.15 m/s |
| 抛掷 光标12 m/s：握住期 / 松手后 | **103.2 / 83.6** | 6.19 / 5.01 | 到顶，被内核自己的刚体上限6.0 m/s 收着 |
| 拖动跟随 光标3 m/s | **50.1** | 3.00 | |
| 拖动跟随 光标12 m/s | **166.3** | 9.98 | 子步内另有10 m/s·dt 的限幅 |

**裁定：不能做全局兜底。** 决策181 取40 mm/帧的依据是「决策120 实测正常抛掷1.52 m/s＝25.3 mm/帧，
40 mm 还留58%余量」。那个数只是一次抛掷的读数。扫过整档之后，**合法运动里有好几档越过40 mm/帧**：
光标3 m/s 的抛掷松手后就已经43.6 mm/帧，光标6 m/s 到82.9，拖动到166.3。
更根本的一点：内核自己的刚体速度上限是 `PhysicsWorld.maxVertexSpeed = 6.0` m/s，**合100 mm/帧**；
全局夹40 mm/帧等于在它下面再压一道2.4 m/s 的刚体闸，而那正是决策147 判过不能加的东西
（决策147 原话：刚体分量不该夹，理由是抛出去的球会被拉到0.9 m/s；这里只是把0.9 换成2.4，性质不变）。

世界尺度换算可以佐证这几个数不是极端值：2.317 m 对应13.6英寸屏，即世界是物理屏的约8倍，
所以光标在物理屏上走0.375 m/s 就已经是世界3 m/s。「拖着气球扫过屏幕」是日常操作，不是极限操作。

**因此作用域改为**：`(b.retreat.isRetreated && b.retreat.speedLimitRemaining > 0) || b.normalLayerEntryRemaining > 0`，
即「正在退避中的那0.35秒限速窗口」加「刚进普通层的0.35秒」。贴住（`pins`）、抓取中、拖动中的球一律豁免。

第二个入口（刚进普通层）是本次加的，不在任务书的两个选项里，理由见第4节：只挂在退避限速窗口上时，
显式 `setLayer` 把埋在窗口下的球摆回普通层那一下（实测141.7 mm）拦不住，而那正是决策169 的机理。

## 3. 异常侧：改前 / 改后（实测）

场景：`bandWindows(band: 0.95, cols: 3)`，6只 round，先在空屏落定120帧再压上横带。
复现口径与 `data/investigations/wip-merge-retreat-half/README.md` 第89行那条一致。

| 量 | 改前 | 改后 |
|---|---|---|
| 退避成立那一帧的质心位移（退避起30帧窗口内最大） | **97.5 mm**（5.85 m/s） | **40.0 mm**（2.40 m/s） |
| 逐球：退避时面积亏空 | 0.595 / 0.616 / 0.629 / 0.640 / 0.695 | 同（退避时刻与亏空不变） |
| 逐球：退避起30帧内峰值 mm | 97.5 / 83.0 / 82.7 / 79.9 / 74.0 | 40.0 / 40.0 / 40.0 / 40.0 / 40.0 |
| 返回普通层那一帧（窗口缩到30%，走 `returnToNormal`） | **57.8 mm**（3.47 m/s） | **38.7 mm** |
| 逐球：返回起30帧内峰值 mm | 57.8 / 30.5 / 17.1 / 7.7 / 6.1 | 38.7 / 32.8 / 29.8 / 25.1 / 14.5 |
| 决策169 构造（埋在90%窗口正中的球被 `setLayer` 摆回普通层） | **141.7 mm**（8.50 m/s） | **40.0 mm** |
| 退避后30帧飞行距离（逐球） | 1225 / 1291 / 1124 / 1057 / 342 mm | 1072 / 991 / 960 / 934 / 369 mm |
| `press_main --throwtest` 序列被夹住的次数 | — | **0** |

改前的数取自 `147b7a1` 的工作树，改后的数取自「`git archive HEAD` 加我改的三个核心文件」的隔离快照
（工作树里另一位 agent 的 `ContactSolver.swift`／`SoftBalloon.swift` 改动会影响这一位小数：
同一条命令在工作树上「返回普通层那一帧」读到 40.0，在隔离快照上读到 38.7。两者都在上限以内）。

亏空0.595到0.695 落在 `PROJECT_STATUS.md` 第八节第1条记的0.53到0.71 区间内，
峰值97.5 mm 落在那条记的96到123 mm 区间内——复现的是同一件事。

**一条要如实记下的局限**：这道闸夹的是**位置**，按决策181 的硬要求当作搬运、不碰速度，
所以它**只消掉单帧的瞬移，不消掉那股刚体速度**。退避后30帧的飞行距离由约1.1 m 降到约1.0 m，
并没有降到零——0.35秒窗口一过，球仍按它自己的速度飞。要连这一段一起管，就得夹刚体速度，
那是决策147 明确判过不能做的。需求方报的「一帧跳大半个屏幕」已解决；「之后飞掉1.5 m」只减轻了约10%。

## 4. 为什么还要「刚进普通层」这第二个入口（实测）

只挂在退避限速窗口上时，`--dispcap --scene teleport` 仍然量到141.7 mm：
`setLayer`（右键菜单的层级项，决策165）会 `b.retreat.reset()`，点不起限速窗口；
而球一进普通层就开始与窗口碰撞，接触求解要在一帧里推平整份驻留穿透。
这与决策169 那382 mm 是同一个机理，只是入口不同。

加上这个入口之后 141.7 → 40.0 mm。
**只认「进普通层」而不是「任何换层」**，是为了不碰抓取：`grabBegin` 把退避中的球提到 `.front`、
`restoreGrabPromotedLayer` 还回 `.behind`/`.front`，两者都不会把层级设成 `.normal`，抛掷因此不受影响。

`setLayer` 在 `step` 最开头的命令处理阶段就生效，早于 `beginFrame`，所以换层要与**上一帧末**的层级比
（`BalloonInstance.lastFrameEndLayer`），拿帧首层级比是看不到它的——这一版写错过一次，实测就是拦不住。

## 5. 一处必须记下的中间发现（实测）：气量近零的球会「同帧退避又返回」

第一版作用域写的是 `b.retreat.speedLimitRemaining > 0`（不带「正在退避中」这个限定），
结果 `press_main --throwtest round --puffs 2` 的抛掷被夹了5帧：

```
帧574 球1 来路positionCorrection 原始47.9 mm 夹掉7.9 mm
帧575 球1 来路positionCorrection 原始45.8 mm 夹掉5.8 mm
帧576 球1 来路positionCorrection 原始43.7 mm 夹掉3.7 mm
帧577 球1 来路positionCorrection 原始41.8 mm 夹掉1.8 mm
帧578 球1 来路positionCorrection 原始40.1 mm 夹掉0.1 mm
```

`--dispcap --scene throwtest --verbose` 打出来的状态是「层=normal、退避=否、限速余0.150」——
也就是说**限速窗口在一只完全正常飞行的球上亮着**。追下去：`--throwtest` 的前置是
`.inflate(.toEmpty)` 之后空放420帧，空球的 `standardAreaDeficit()` 恒在「压扁」门限之上，
攒够3.0秒驻留期就退避；退避层里 `observeRetreated` 当场又成立（屏幕上没有窗口，重叠为0），
于是**在同一帧内退避又返回**，层级看上去没变过，但 `beginSpeedLimit` 已经把0.35秒点亮了。

这条是既有行为、与本次改动无关，但它说明 `retreat.speedLimitRemaining` 不能单独当作「正在退避」的判据。
作用域加上 `isRetreated` 之后，抛掷的夹住次数由5降到**0**，`--throwtest` 三个档位全部逐位相同。
（这个「空球在空屏幕上反复退避又返回」本身值不值得修，本次未改、未定论，留给编排者。）

## 6. 正常抛掷逐位不变（实测）

`press_main.swift --throwtest round --puffs {1,2,20}`，改前/改后 `diff` **三档全部逐位相同**。

puffs=2（气量10%，最接近决策120 记的那一组）：

```
t_s  质心速度  方向deg  段速度变化%  段方向变化deg
0.25  1.5499   1.0      +0.0        +0.0
0.50  0.9836   2.0      -36.5       +1.0
...
2.00  0.1559   4.0      -23.1       +0.1
4.00  0.0225   4.4      -20.8       +0.0
汇总：最大单段方向变化1.0 deg，最大单段掉速36.5%
```

**一处如实更正**：决策120 记的「round 1.52→0.15 m/s、16段内方向只变0.2°」在今天的 main 上**复现不出原样**。
本机 puffs=2 跑出 1.5499 起、2.00 s 时0.1559（这两个数与「1.52→0.15」对得上），
但16段跑满到4.00 s 是0.0225，且最大单段方向变化是1.0°不是0.2°。
puffs=1 起始1.6132、最大单段转1.2°；puffs=20 起始1.6521、最大单段转0.5°。
决策120 之后经过了决策147、164 到 187 一连串改动，那组数的精确配置已不可考。
因此本次的「逐位不变」判据是**同一条命令改前对改后逐字节相同**，三档都做了；
决策120 原文那三个数字本身不能作为逐位判据用。

## 7. 决策147 的 `--throwcrowd`：有微小差异，且是设计内的（实测）

`press_main --throwcrowd round`（球先因拥挤退避到 `.front`，再被抓起抛出）改前/改后**不逐位相同**：

| 量 | 改前 | 改后 |
|---|---|---|
| 松手0.25 s 质心速度 | 0.7605 m/s | 0.7650 m/s（+0.59%） |
| 最大单段方向变化 | 0.0 deg | 0.0 deg |
| 最大单段掉速 | 27.9% | 27.9% |
| 3.00 s 质心 x | 1.858 m | 1.864 m |

差异来自抛掷**之前**那一段：球因拥挤退避时这道闸生效了，起始几何被搬了几毫米，下游整体跟着偏。
决策147 的验收判据（单调衰减、最大单段方向变化0.0度）两边完全一致。
抛掷本身没有被夹（`--scene throwtest` 的夹住次数为0）。

## 8. 参考对照 A 到 E：逐位不变（实测）

跑之前 `git status` 显示 `Sources/BalloonCore` 下有 `ContactSolver.swift`（另一位 agent 正在改）
加我的三个文件有改动，因此**没有直接拿工作树 amalgamate**：
`git archive HEAD` 到临时快照目录，只把我改的三个文件覆盖上去，再 `amalgamate.py` + `swiftc -O`。

```
本次(带位移上限)  md5 = 5f3d81379cfd2a76207b7d702f27de96
仓库基线          md5 = 5f3d81379cfd2a76207b7d702f27de96   （data/tests/swift-reference-run-2026-09-17.json）
去掉 elapsedSeconds 后逐字节相同
compare_reference.py：failures=0，68项
生成的报告与仓库内 data/tests/p1-reference-comparison.md 除标题行外逐行相同
```

（md5 与决策180 记的 `bdcf5a12...` 不同，是因为本次规范化用的是 `json.dumps(sort_keys, separators)`
而不是那次的文本剔除；判据是**本次与仓库基线在同一套规范化下相同**，这一条成立。）

结构上也说得通：`ReferenceExperiments` 直接调 `SoftBalloon.substep`，根本不经过 `PhysicsWorld`，
这道闸在 `PhysicsWorld.endFrame` 里，A 到 E 不可能被它碰到。

## 9. 触发记录（决策181 第三条硬要求）

`PhysicsWorld.frameDisplacementClampLog: [FrameDisplacementClampRecord]`（滚动窗口，
上限 `PhysicsWorld.maxFrameDisplacementClampLog = 256`），每条记：
`tick`（与 `WorldSnapshot.tick` 同一口径）、`balloonID`、`cause`、`rawDisplacement`（夹前位移，米）、
`clamped`（夹掉多少，米）。`cause` 三值：
`retreatLayerChange`（这一帧退避换层）、`returnToNormal`（这一帧回到普通层）、
`positionCorrection`（层级没动，仍在窗口内——多半是接触求解或别的位置修正）。

累计计数走快照：`WorldSnapshot.frameDisplacementClampCount`（默认值构造，既有构造点不必改）。
本次**没有做 UI**。

## 10. 设置项

| 层 | 名字 | 单位 | 默认 | 位置 |
|---|---|---|---|---|
| 内核 | `PhysicsSettings.maxFrameDisplacement` | m/帧 | 0.040 | `PhysicsSettings.swift:176` |
| 应用 | `AppSettings.maxFrameDisplacementMM` | mm/帧 | 40 | `AppSettings.swift:328` |
| 换算 | `p.maxFrameDisplacement = s.maxFrameDisplacementMM * 1e-3` | | | `SettingsStore.swift:166` |
| 界面 | 「单帧位移上限」滑块，1到1000 mm | | | `SettingsTabs.swift:268`，放在「退避与柔软程度」一节里退避遮盖阈值之后 |
| 文案 | 中英日三语 | | | `Localization.swift` |

夹紧下限1 mm 是防误设成0 把气球钉死；上限1000 mm/帧（60 m/s）等于关掉这道闸。
内核侧取 `.infinity` 也是关掉（`guard cap.isFinite, cap > 0`）。

## 11. 测试

两轮都跑了，**全部 0 失败**。一轮在工作树上（里面还带着另一位 agent 正在改的
`ContactSolver.swift`／`SoftBalloon.swift`），一轮在「`git archive HEAD` 加我改的 7 个文件」的隔离快照上
（`.build-iso`），后者才是只归因于本次改动的那一份。

| 套件 | 执行数 | 失败数（工作树 / 隔离快照） | 隔离快照耗时 |
|---|---|---|---|
| `FrameDisplacementCapTests`（新增） | 6 | 0 / 0 | 327 s |
| `CoveredScreenTests` | 9 | 0 / 0 | 1384 s（工作树 1479 s） |
| `RetreatCoverageTests` | 5 | 0 / 0 | 33 s |
| `ContactTests` | 4 | 0 / 0 | 0.3 s |
| `SurfaceForceTests` | 13 | 0 / 0 | 75 s |
| `WorldTests`（`--filter WorldTests` 同时命中 `LegacyPhysicsWorldTests`） | 18 | 0 / 0 | 29 s |
| `LegacyPhysicsWorldTests`（单独过滤） | 5 | 0 / 0 | 0.002 s |
| `GrabAnchorTests` | 3 | 0 / 0 | 76 s |

（`--filter RetreatTests` 匹配不到任何用例，类名是 `RetreatCoverageTests`，`Executed 0 tests` 不算通过——
决策180 那次的坑，这次按类名过滤，每一行都有非零执行数。）

新增 `Tests/BalloonCoreTests/FrameDisplacementCapTests.swift`，6条：

- `testRetreatOnsetTeleportsWhenCapIsOff`：上限取无穷时，退避那一帧确实越过40 mm，且退避时亏空>0.5
  ——先证明场景真的复现了缺陷，否则下一条可能只是因为没触发。
- `testRetreatOnsetFrameDisplacementIsCapped`：**决策181 要求补的那条守门判据**，量的是退避成立那一帧
  （不是「返回普通层之后」），并检查记录里有来路、原始位移大于上限。
- `testBuriedBalloonReturningToNormalDoesNotTeleport`：决策169 那条路径（窗口缩小 → `returnToNormal`，
  球仍埋在窗口里）。
- `testCapIsAdjustableThroughSettings`：上限调到20 mm 与200 mm 的 A/B。
- `testClampLogIsBoundedAndSurfacedInSnapshot`：记录按上限截断、快照带得出计数、
  `rawDisplacement - clamped` 正好等于上限。
- `testInfiniteCapNeverClamps`。

**量测窗口取退避后15帧（0.25 s）而不是30帧**：这道闸只管0.35秒（21帧），
窗口若比它长，量到的是闸失效之后的自由飞行，那不是这条判据要管的事。
改前的97.5 mm 峰值出现在退避后4帧以内，15帧绰绰有余。

## 12. 没做的 / 留给下一步

1. **退避后那股刚体速度没动**（第3节末）。要连「30帧飞掉1 m」一起管，只能夹刚体速度，与决策147 冲突，
   需求方定案。
2. **气量近零的球同帧退避又返回**（第5节），既有行为，本次只是绕开它，没修、没定论。
3. **UI 不显示夹住计数**，`WorldSnapshot.frameDisplacementClampCount` 已经带出来了，接一个只读显示即可。
4. **应用层换算没有单元测试**：`Tests/BalloonSpaceTests/SettingsTests.swift` 不在本次可改文件之列，
   `testPhysicsMapping` 里加一行断言即可。
5. **上限值 40 mm 本身没有标定**，沿用决策181 定的数。第2节的表说明它对退避这条路径是够用的
   （拦下97.5、57.8、141.7 三处），但「40 还是 60 更好看」没有实机评价。
