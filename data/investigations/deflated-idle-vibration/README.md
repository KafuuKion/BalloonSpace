# C2放气态静置振动基线

本探针只使用现有`BalloonCore`静态开关，不修改Core。场景固定为seed7、零重力、关闭球皮和气嘴漏气；每次一只球先标准态240帧，再执行`toEmpty`放气480帧，最后不施加任何逐帧`setVelocity`或`translate`静置600帧。每帧记录质心、实际顶点速度去刚体平移与转动后的形变速度RMS、相邻帧刚体对齐后的形变位移二阶差RMS、面积、最大λ、自交边对数、位移夹断增量和质心跳变。10秒谱使用hold段每帧全顶点刚体对齐后的x/y位移功率。

## 命令

```bash
mkdir -p /private/tmp/balloon-c2-probe
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o /private/tmp/balloon-c2-probe/idle.swift
swiftc -O /private/tmp/balloon-c2-probe/idle.swift -o /private/tmp/balloon-c2-probe/idle
/private/tmp/balloon-c2-probe/idle --shape treble --case baseline > data/investigations/deflated-idle-vibration/treble-baseline.raw.txt
/private/tmp/balloon-c2-probe/idle --shape treble --case membraneBendingOff > data/investigations/deflated-idle-vibration/treble-membraneBendingOff.raw.txt
/private/tmp/balloon-c2-probe/idle --shape treble --case neckStretchClampOff > data/investigations/deflated-idle-vibration/treble-neckStretchClampOff.raw.txt
/private/tmp/balloon-c2-probe/idle --shape treble --case selfCCDOff > data/investigations/deflated-idle-vibration/treble-selfCCDOff.raw.txt
/private/tmp/balloon-c2-probe/idle --shape treble --case diagnosticSelfCollisionOff > data/investigations/deflated-idle-vibration/treble-diagnosticSelfCollisionOff.raw.txt
/private/tmp/balloon-c2-probe/idle --shape treble --case selfCollisionUntangleOff > data/investigations/deflated-idle-vibration/treble-selfCollisionUntangleOff.raw.txt
/private/tmp/balloon-c2-probe/idle --shape treble --case unfoldOff > data/investigations/deflated-idle-vibration/treble-unfoldOff.raw.txt
/private/tmp/balloon-c2-probe/idle --shapes round,heart,treble,notes,donut,bunny,rabbit-cookie --case baseline > data/investigations/deflated-idle-vibration/baseline-seven.raw.txt
```

Swift合并文件和可执行文件均在`/private/tmp/balloon-c2-probe`，没有覆盖`data/tests/amalgam.swift`。本机为MacBook Air、Apple M5、10核、16GB，macOS 26.5.1（25F80），Apple Swift 6.3.3。treble基线运行约2.86秒，逐旗子六次合计约12.5秒，七形状基线约7.36秒。

修正量具后使用`corrected-idle`重跑同一组，并增加一个`selfCapsuleRadius=3mm`候选；每次用`--vertices-out`另存hold段全顶点CSV。修正版可执行文件仍在`/private/tmp/balloon-c2-probe`，修正版数据在`corrected/`，treble八次约29秒，七形状baseline约7秒。

随后只补跑treble的baseline与`selfSkinHalfMillimeter`（`PhysicsWorld.selfCapsuleRadius=0.0005`、`PhysicsWorld.diagnosticsCapsuleRadius=0.0005`），没有重跑全表。既有`diagnosticStageHook`在同一body、同一子步记录各阶段相对该子步起点的位移RMS和顶点峰值，结果在`corrected/stage/`。

## 初版结果作废

目录根部的CSV和谱峰是初版量具结果，不能用于物理判断：初版错误地把`previousPositions`（最后一个子步起点）按1/60秒计算成帧速度，把速度RMS做了二阶差，并用速度RMS标量做谱。修正后的数据全部在`corrected/`。

## 修正版初步证据

修正版treble基线在最后600帧的最大形变速度RMS为0.10162m/s，形变位移二阶差RMS为0.003870m，最大λ为15.59，自交边对数峰值21，10秒位移谱主频0.1Hz。逐旗子结果如下：

| 单变量 | 最大形变速度RMS m/s | 最大二阶差RMS m | 最大λ | 自交边对数峰值 | 主频 Hz |
|---|---:|---:|---:|---:|---:|
| baseline | 0.10162 | 待修正版重跑 | 15.59 | 21 | 0.1 |
| membraneBendingScale=0 | 0.10836 | 待修正版重跑 | 27.52 | 13 | 0.1 |
| neckStretchClamp=.off | 0.11770 | 待修正版重跑 | 18.59 | 21 | 0.2 |
| selfCCDEnabled=false | 0.12530 | 待修正版重跑 | 8.71 | 24 | 0.1 |
| diagnosticSelfCollision=false | 0.00002 | 0 | 1.01 | 0 | 1.1 |
| selfCollisionUntangle=false | 0.11652 | 待修正版重跑 | 27.14 | 15 | 0.1 |
| unfoldRate=0 | 0.08180 | 待修正版重跑 | 33.68 | 18 | 0.1 |
| selfCapsuleRadius=3mm | 0.03345 | 待修正版重跑 | 7.30 | 0 | 0.1 |

`diagnosticSelfCollision=false`显著降低形变速度与二阶差，同时消除自交。`selfCapsuleRadius=3mm`也把形变速度RMS降到0.03345m/s、二阶差降到0.000995m、自交降到0，说明16mm自碰撞壳厚是放气细部的重要候选因素。两者仍不能区分「壳厚触发」和「自碰撞投影法向」的后续影响，下一步应使用既有`SoftBalloon.diagnosticStageHook`按阶段采样，不扩展旗子组合扫描。

`selfSkinHalfMillimeter`的现有留档可确认速度RMS峰值约`0.000098707m/s`、最大λ`1.011732`、自交`0`、hold段全谱主频`1.1Hz`；二阶差必须从修正版连续帧对齐位移计算，现有旧raw中的该列作废。阶段记录的定义已核实：每个阶段值都是同一子步起点`1预测+膜`保存的positions到该阶段positions的累计刚体对齐位移，不是相邻阶段差，也不能据此直接断言某阶段注入了最大位移。现有阶段值中`4边后`RMS`0.000005091m`、同帧顶点峰值`0.000027712m`，frame`1320`、substep`2400`；baseline阶段最大累计RMS为`5形状后`的`0.000798189m`、同帧顶点峰值`0.009875772m`，frame`1286`、substep`2262`。

## XCTest旧Core红测

命令：`swift test --disable-sandbox --scratch-path /private/tmp/balloon-c2-tests --filter DeflatedIdleStabilityTests`。旧Core执行1个测试、4个断言失败，耗时100.287秒。treble：形变速度RMS峰值`0.1128030648831409m/s`，位移二阶差RMS峰值`0.0024043353002538496m`；notes：`0.045680904626794264m/s`、`0.001429925823132377m`。两形状均超过门禁`0.002m/s`和`0.0001m`，失败原始日志为`old-core-deflated-idle-xctest-red.log`。

谱的`0.1Hz`是全频段主峰，保留为主报告口径；它不等同于高频颤动频率。若后续需要单独看真实颤动，应从已留存的全顶点位移CSV上计算`>=2Hz`频段峰，不能替换全谱主峰。

七形状baseline的hold段主频和最大形变速度RMS：round`0.1Hz/7.898e-6m/s`、heart`0.1Hz/1.8153e-5m/s`、treble`0.1Hz/0.10162m/s`、notes`28.2Hz/0.04568m/s`、donut`0.1Hz/0.000455m/s`、bunny`0.1Hz/0.001261m/s`、rabbit-cookie`0.1Hz/1.8836e-5m/s`。修正版原始逐帧CSV在`corrected/`，其中`*.vertices.csv`保留hold段每帧全顶点原始位置和刚体对齐位移；`*.spectrum.txt`为每次运行的位移谱峰记录，`*.time.txt`为运行耗时，`*.raw.txt`保留探针原始输出。根目录旧CSV和谱峰仅作错误量具的留档。

## 暂存测试与离线重算

`DeflatedIdleStabilityTests.swift`目前暂存于`pending-tests/`，因为Core尚未修复；将来实施修复时再移回`Tests/BalloonCoreTests/`，执行红绿回归。`slack-candidate/seven.raw.txt`是旧版量具临时原型：其中velocity、λ和自交列有效，secondDiff列无效，不用于判断。`corrected/tools/recompute_unweighted_second_difference.py`可从顶点CSV重算连续帧位移二阶差，但CSV不含质量，只能得到非加权RMS，不能冒充XCTest的质量加权值，也未据此重跑全表。

## 当前冷数据入口（2026-10-14）

`corrected/baseline-seven.vertices.csv` 与 `slack-candidate/seven.vertices.csv` 的完整原始轨迹已冷保存；恢复入口为 [顶点证据包](../../archives/deflated-idle-vertex-evidence-20261014/README.md)。运行历史分析前先在新目录恢复并核对成员SHA，再按台账取回需要的输入；不能依赖 deprecated 原件。既有 corrected 有效七形状与 slack prototype 的 secondDiff 无效边界保持不变，压缩不产生新的物理验收。
