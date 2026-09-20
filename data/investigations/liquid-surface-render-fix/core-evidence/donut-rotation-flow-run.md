# donut旋转时腔间液体流动：运行记录

只读证据探针，回答需求方问题："donut旋转时，水能不能顺利、无阻碍地在腔间流动，重新分布到当前
最低的那些腔？还是会卡在最初那个腔里？"。不改`Sources/`，不提交，不push。
Worktree：`claude/water-render-fix`分支的独立worktree
（`/private/tmp/claude-504/-Users-kion-ct-Documents-Dev-BalloonSpace/3f4ad789-c610-42eb-8264-f99a8fc29643/scratchpad/water-render`）。

## 探针做了什么

在`Tests/BalloonCoreTests/LiquidSurfaceEvidenceProbeTests.swift`（临时文件，交付前已删除，
源码归档为本目录`DonutRotationFlowProbe.swift.txt`）里新增两条用例：
`testDonutRotationFlowFast`、`testDonutRotationFlowSlow`。起手复用归档探针
`LiquidSurfaceEvidenceProbeTests.swift.txt`的建球与准备阶段口径（真实命令`.setNextGas(.air)` +
`.inflate(mode: .toStandard, cursor: nil)`标准充气，准备阶段直接改`GasMixture`把部分气体折算成水，
与`LiquidCommandTests`同一口径），另写了旋转与逐帧记录部分：

1. donut标准充气、静置0.5 s后，取顶点平均y最高的那个腔（本机实测恒为`s2`）为"顶部腔"，
   把它60%的标准空气摩尔数按`removedGasVolume = convertMoles·RT/p`折算成等体积液态水
   （`GasMixture.liquidVolume`），直接`GasNetwork.setMixture`写回；其余5个腔（s1、s3、s4、s5，
   加气嘴喉道）水量仍为0。
2. 静置2 s（120帧），记录起始单腔基线。
3. 偏心抓取：在**除气嘴喉道外**的所有腔顶点里，取离质心最远的一个顶点（避免抓到细软的气嘴附肢），
   真实命令`.grabBegin(id:worldPoint:)`抓住它。
4. 画圆驱动旋转：光标目标点每帧按`center = 当前质心 + 半径·(cosθ, sinθ)`重算并发`.grabMove`，
   `θ`从抓取时的角度匀速转满360度（`rotationFraction`帧内完成，故90/180/270度分别落在
   25%/50%/75%帧处）。圆心取**每帧最新的质心**而不是抓取瞬间的固定点——手动排查过两种口径
   （见下方"诊断"一节），固定圆心时60%抓取合力的平移分量会把整只气球拖离固定圆心，画的圆立刻
   偏离气球实际位置，实测转动幅度反而更小；圆心跟质心走更接近"用户拿光标跟着气球画圈"的直觉操作，
   也是实测两种口径里转动幅度更大的一种。
   - 快变体：360帧（6 s）转满一圈。
   - 慢变体：1080帧（18 s，快变体的3倍），检验结果是否与转动速率有关。
5. `.grabEnd`，再静置1 s（60帧）。
6. 每一帧（含静置、旋转、松手后）都读`world.step(...)`返回的快照时刻，直接遍历
   `SoftBalloon.regions`（全部7个区域：s0..s5 + 气嘴喉道），记录该区域的`liquidVolume`、
   `fillFraction`（= `liquidVolume / region.volume()`，与`PhysicsWorld.liquidSurfaces(of:env:)`
   同一口径）、`isThroat`，以及该区域顶点在重力上方向（世界+y，`env.gravity = (0, -g)`）上的
   平均高度。
7. 另外用抓取顶点相对质心夹角的解卷绕轨迹粗测"气球实际转了多少度"（诊断量，不进CSV，只在
   测试`print`里报告`achievedRotationDeg`/`peakRotationDeg`）。
8. 断言只有`rows.count > 0`；液体总量守恒不是断言，是CSV分析里手工核对的结果（见下方）。

覆盖donut一种形状，两种转速。

## 执行的命令

```bash
cd /private/tmp/claude-504/-Users-kion-ct-Documents-Dev-BalloonSpace/3f4ad789-c610-42eb-8264-f99a8fc29643/scratchpad/water-render
swift test --filter LiquidSurfaceEvidenceProbeTests 2>&1 | tee /tmp/donut_rotation_run2.log | tail -30
```

（正式产出CSV前，为排查"画圆到底有没有真的让donut绕自身转动"，先用两个临时诊断变体各跑了一次
`swift test --filter testDiagnosticGrabCircleTracking`，不产出CSV，诊断结论见下方"诊断"一节；
诊断代码已从最终探针里移除，未留存。）

## 原始输出尾部（正式两条用例）

```
Building for debugging...
[0/11] Write sources
[1/11] Write swift-version--58304C5D6DBC2206.txt
[3/5] Compiling BalloonCoreTests LiquidSurfaceEvidenceProbeTests.swift
[4/5] Emitting module BalloonCoreTests
[4/6] Write Objects.LinkFileList
[5/6] Linking BalloonSpacePackageTests
Build complete! (1.66s)
Test Suite 'Selected tests' started at 2026-09-20 08:33:18.585.
Test Suite 'BalloonSpacePackageTests.xctest' started at 2026-09-20 08:33:18.586.
Test Suite 'LiquidSurfaceEvidenceProbeTests' started at 2026-09-20 08:33:18.586.
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testDonutRotationFlowFast]' started.
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testDonutRotationFlowFast]' passed (28.035 seconds).
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testDonutRotationFlowSlow]' started.
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testDonutRotationFlowSlow]' passed (61.965 seconds).
Test Suite 'LiquidSurfaceEvidenceProbeTests' passed at 2026-09-20 08:34:48.586.
	 Executed 2 tests, with 0 failures (0 unexpected) in 89.999 (90.000) seconds
Test Suite 'BalloonSpacePackageTests.xctest' passed at 2026-09-20 08:34:48.586.
	 Executed 2 tests, with 0 failures (0 unexpected) in 89.999 (90.000) seconds
Test Suite 'Selected tests' passed at 2026-09-20 08:34:48.586.
	 Executed 2 tests, with 0 failures (0 unexpected) in 89.999 (90.001) seconds
[fast] rows=3794 topChamber=s2 settleFrames=120 rotationFrames=360 achievedRotationDeg=-3.4887664304362764 peakRotationDeg=115.81407113049504
[slow] rows=8834 topChamber=s2 settleFrames=120 rotationFrames=1080 achievedRotationDeg=-3.4339631958428827 peakRotationDeg=180.6499839060464
```

`achievedRotationDeg`＝松手时抓取顶点相对质心夹角，相对开始抓取时累计转过的角度（解卷绕）；
`peakRotationDeg`＝整个抓取过程中这个累计角度达到过的最远值（同号方向的峰值）。
两条都接近0（说明松手时气球差不多转回了起点附近），但过程中的峰值分别到过115.8度（快）、
180.6度（慢）——即气球确实被明显转动过，只是没能转满一整圈就被重力荡回去了，见下方"诊断"。

## 产出文件

- `data/investigations/liquid-surface-render-fix/core-evidence/donut-rotation-flow-fast.csv`
  （3794行含表头，542帧×7区域）
- `data/investigations/liquid-surface-render-fix/core-evidence/donut-rotation-flow-slow.csv`
  （8834行含表头，1262帧×7区域）
- 列：`frame,time_s,region,isThroat,liquidVolume_m3,fillFraction,heightAboveGravity_m`

帧号含义（两个文件通用）：0~119静置（2 s）；120抓取瞬间；121~(120+旋转帧数)画圆驱动；
之后1帧`.grabEnd`；再60帧松手静置（1 s）。快变体旋转帧数360（帧121~480），
慢变体1080（帧121~1200）。

## 诊断：画圆到底有没有让donut真的转起来

正式产出前，用相同建球/抓取逻辑加了临时打印（未保留在最终文件里），对比了两种"圆心"取法：

1. **圆心固定在抓取瞬间的质心**（归档探针`Phase B`同款口径，只是把圆心从"抓取点本身"
   改成"质心"）：180帧转一圈，抓取顶点相对质心的夹角只从84度爬到129度就掉头，
   质心本身被平移带偏最远达0.114 m（donut自身半径量级约0.13~0.17 m，即质心漂移已经和
   气球尺寸同量级）——大部分抓取合力在把整只气球一起拖着走，而不是绕自身转。
2. 同样固定圆心，把水量从60%降到10%（验证"是不是水太重、自稳定力矩把气球扶正"）：
   夹角轨迹几乎不变（84→135度再回落），说明主因不是水的重量，是抓取本身的力学口径——
   `PhysicsWorld.swift`里`grabBodyShare = 0.6`（60%合力按质量比例摊给全身，产生的是平移
   而非力矩）、`grabMaxForce = 2.0`与`grabMaxForceWeightMultiple = 1.0`（合力上限取
   `max(2 N, 1倍自重)`）共同限制了能用于转动的力矩上限，与气球本身轻重无关
   （合力上限与惯量都随质量缩放，角加速度量级基本不变）。
3. **圆心改成每帧的当前质心**（最终采用的口径）：同样180帧转一圈，夹角从84度一路爬到约
   191度（越过半圈）才掉头回落，转动幅度明显更大——这是正式两条用例采用的口径。

即便如此，快/慢两个正式变体在松手时都荡回了起点附近（`achievedRotationDeg`绝对值
仅3.4~3.5度），过程中峰值转动115.8度（快）、180.6度（慢）。这与该模型下抓取合力的力矩上限
及"水一旦沉到最下面，会像不倒翁一样有一个把整只气球扶正的重力力矩"是相符的：单点抓取画圆
能把donut明显掰离原位（超过半圈），但暂时还不足以把它整只"掰过顶"转完一整圈再稳定住；
放松抓取后，气球会荡回水原本沉底的那个朝向。

这是抓取工具本身的力学限制，不是本次要回答的液体流动问题；相关分析见回复正文，
另有独立任务可评估是否需要为"转动/翻面"单独设计手势或参数，本次不在范围内、未做任何改动。
