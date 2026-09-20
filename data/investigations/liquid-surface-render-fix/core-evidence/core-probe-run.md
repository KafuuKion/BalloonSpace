# LiquidSurfaceSnapshot证据探针：运行记录

测量only，不改`Sources/`，不提交，不push。Worktree：`claude/water-render-fix`分支的独立worktree。

## 探针做了什么

新增只读测试`Tests/BalloonCoreTests/LiquidSurfaceEvidenceProbeTests.swift`（两条用例：
`testLiquidSurfaceEvidenceRound`、`testLiquidSurfaceEvidenceDonut`）：

1. `PhysicsWorld.liquidSurfacesEnabled = true`（测试结束`defer`还原为`false`）。
2. 造一只打结的球，真实命令`.setNextGas(.air)` + `.inflate(mode: .toStandard, cursor: nil)`
   把它标准充气（纯空气，走满`effectiveTransitionDuration`）。
3. 准备阶段（与`LiquidCommandTests`里同类准备一致，不是被测动作）：对每个`chamberIndices`
   按腔序号循环取0.08／0.50／0.92三档比例，把该比例的气体摩尔数按环境等效体积折算成水
   （`removedGasVolume = convertMoles·RT/p`，等效体积守恒，几何基本不动），
   直接调`GasNetwork.setMixture`写回。刻意覆盖`fillFraction`接近0和接近1两端。
4. 之后全部是真实`WorldCommand`并逐帧记录：
   - Phase A：静置0.5 s（30帧）。
   - Phase B：偏离质心0.12 m抓取（`.grabBegin`），光标画圆两圈、半径0.15 m、3 s（180帧，`.grabMove`）。
   - Phase C：仍抓着的同时，在球皮沿+x方向最远顶点`.surfaceForceBegin(mode: .press)`，
     光标按正弦轨迹来回扫1.5 s（90帧，`.surfaceForceMove`），然后`.surfaceForceEnd`。
   - Phase D：继续画圆2 s（120帧），然后`.grabEnd`。
   - Phase E：松手后自由摆动/晃荡2 s（120帧）。
   每一帧都读`world.step(...)`返回的`WorldSnapshot`里该球的`BalloonSnapshot.liquidSurfaces`
   （非nil才有行），把`LiquidSurfaceSnapshot`逐字段写进CSV一行。
5. 只断言`rows.count > 0`，其余不作行为判断。

覆盖了`round`（单腔）与`donut`（6腔，多腔）两种形状。

## 执行的命令

```bash
cd /private/tmp/claude-504/-Users-kion-ct-Documents-Dev-BalloonSpace/3f4ad789-c610-42eb-8264-f99a8fc29643/scratchpad/water-render
swift test --filter LiquidSurfaceEvidenceProbeTests 2>&1 | tail -40
```

## 原始输出尾部

```
Another instance of SwiftPM (PID: 6411) is already running using '.../.build', waiting until that process has finished execution...Building for debugging...
[0/10] Write swift-version--58304C5D6DBC2206.txt
Build complete! (0.09s)
Test Suite 'Selected tests' started at 2026-09-19 22:47:46.209.
Test Suite 'BalloonSpacePackageTests.xctest' started at 2026-09-19 22:47:46.210.
Test Suite 'LiquidSurfaceEvidenceProbeTests' started at 2026-09-19 22:47:46.210.
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testLiquidSurfaceEvidenceDonut]' started.
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testLiquidSurfaceEvidenceDonut]' passed (31.953 seconds).
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testLiquidSurfaceEvidenceRound]' started.
Test Case '-[BalloonCoreTests.LiquidSurfaceEvidenceProbeTests testLiquidSurfaceEvidenceRound]' passed (12.363 seconds).
Test Suite 'LiquidSurfaceEvidenceProbeTests' passed at 2026-09-19 22:48:30.526.
	 Executed 2 tests, with 0 failures (0 unexpected) in 44.316 (44.316) seconds
Test Suite 'BalloonSpacePackageTests.xctest' passed at 2026-09-19 22:48:30.526.
	 Executed 2 tests, with 0 failures (0 unexpected) in 44.316 (44.316) seconds
Test Suite 'Selected tests' passed at 2026-09-19 22:48:30.526.
	 Executed 2 tests, with 0 failures (0 unexpected) in 44.316 (44.317) seconds
[donut] rows=3264 chambers=6 sizeX=0.31854567394507105 sizeY=0.3120664598364521
[round] rows=544 chambers=1 sizeX=0.35177635427283405 sizeY=0.2945441653109489
```

## 产出文件

- `data/investigations/liquid-surface-render-flicker/core-liquid-surface-trace-round.csv`（544行，含表头545行）
- `data/investigations/liquid-surface-render-flicker/core-liquid-surface-trace-donut.csv`（3264行，含表头3265行）

CSV列：`frame,time_s,region,fillFraction,waveLength_m,waveAmplitude_m,originX,originY,normalX,normalY`。

## 分析用的命令

分析未落回`Sources/`，只是临时读CSV的Python脚本（未保留为文件，直接跑的一次性脚本）：

```bash
python3 - <<'EOF'
import csv, statistics as st
# 读两个CSV，算waveLength分布、floor行占比、floor行的waveAmplitude/fillFraction、
# |amplitude|/waveLength比值分布、floor行逐帧振幅符号翻转与增量
EOF
```

结论数字见对Claude的回复正文（本文件只留运行记录，不重复分析叙述）。

## 探针的归档说明

本任务包的文件边界是`BalloonRenderer`与直接相关的App渲染测试。这支探针读的是`BalloonCore`内部状态，
不属于该边界，也不应该让即将重构Core的一方额外背一个32 s的测试，因此不留在`Tests/BalloonCoreTests/`，
而是连同它产出的CSV一起归档在本目录。要重跑就把`LiquidSurfaceEvidenceProbeTests.swift.txt`复制回
`Tests/BalloonCoreTests/LiquidSurfaceEvidenceProbeTests.swift`，执行`swift test --filter LiquidSurfaceEvidenceProbeTests`。
探针只读不写物理状态，唯一的断言是产出行数大于0。
