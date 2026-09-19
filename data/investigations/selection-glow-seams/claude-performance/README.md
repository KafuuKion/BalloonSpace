# B17选中辉光的性能收口

接`data/investigations/selection-glow-seams/README.md`。视觉修复不动，只找并消除决策240引入的渲染成本。基线是本目录父提交`659ef02`，独立worktree分支`claude/b17-performance`，修正提交`d71e80d`，本文件的提交号补记是紧随其后的一次文档提交，已随产品改动整合到main。机器为Apple M5 MacBook Air、16GB、macOS26.5.1，构建为`swift test -c release`。未push。

## 结论

留档里「当前裁剪mask版本GPU中位4.382ms」这个数字不成立，它来自一个不能分辨自身噪声的量具。真正的新增成本有85%在CPU上，`testSelectionMaskReleaseGPUProbe`按设计就测不到。成本的来源是`prepareSelectionMask`里算选中带世界包围框的那五行：它用`map(\.x)`这种key path形式，在数万个带片顶点上不会被特化，比单次遍历慢26.6倍。改成一次遍历后，12只选中球每帧的CPU从14.103ms降到3.411ms，GPU中位从同场景的2.3到3.6ms区间降到0.60ms并且稳定下来。选中带来的GPU增量从2.205ms降到0.160ms。七形状离屏图与改前逐字节相同。

## 一、先查量具

### 量具的口径是对的

`BalloonRenderer.draw`整帧只开一个`MTLCommandBuffer`，12个mask pass、合成pass、尾部pass和resolve pass都编进同一个buffer；`lastGPUSeconds`取的是这个buffer的`gpuEndTime - gpuStartTime`，在`addCompletedHandler`里写。离屏路径`present == nil`走`waitUntilCompleted()`，而`waitUntilCompleted`在完成回调返回之后才返回，所以测试下一行读到的确实是本帧的值，不是上一帧的。这一条正确，不需要改。

### 但它的中位不能用来判断任何修改

同一进程、同一渲染器、同一批球，按留档协议（6帧预热加30帧记录）连跑5组，中位分别是1.690、2.023、3.631、2.599、3.264ms（`before-probe-stability.md`）。同一个协议自己就散在2.1倍的区间里，留档的4.382ms落在这个噪声带的上沿，本次在同一台机器、同一构建下重跑原测试得到的是2.365ms。也就是说，改前改后差一两毫秒的结论，这个量具分辨不出来。

散开的机理是占空比：每帧GPU只干约2ms，CPU却要花约14ms，GPU有85%的时间在空转降频，量到的很大程度上是DVFS状态而不是渲染量。修掉CPU之后同样5组的中位变成0.592、0.599、0.604、0.594、0.593ms（`after-probe-stability.md`），散布从2.1倍收到2%以内。稳定性是CPU修好之后的附带结果，没有单独为量具加任何东西。

### 它结构性地看不到CPU

`lastGPUSeconds`只是GPU侧的时间跨度，CPU的几何准备、缓冲创建与编码都不在里面。本次在渲染器里临时加了分阶段计时（调查后已还原，不在提交里）读到：选中帧主场景编码1.058ms、mask准备10.381ms、尾部编码0.020ms、等GPU2.718ms；未选中帧mask准备为0（`before-cpu-phases.md`）。新增开销的大头在CPU，而且正好落在GPU探针的盲区里。

### 附件传输不是主因（排除掉的假设）

先怀疑过主目标被拆成4个pass导致的4×MSAA附件store/load。写了个与渲染器无关的独立测量：同样1800×1800、bgra8Unorm、4×MSAA私有纹理，每pass只画一个1像素三角形，比「单pass、clear进resolve出」与「clear→store、load→store、load→store、load→multisampleResolve」。差额只有0.191ms，折合每次store+load往返0.064ms（`split-cost.md`）。附件一份49.44MB，这个数字说明驱动并没有真的把整张附件搬进搬出。假设排除，不做任何基于它的改动。

## 二、修正

`Sources/BalloonSpace/BalloonRenderer.swift`的`prepareSelectionMask`里：

```swift
let world = all.map { $0.position }
let minX = world.map(\.x).min()!, maxX = world.map(\.x).max()!
let minY = world.map(\.y).min()!, maxY = world.map(\.y).max()!
```

改成一次遍历、直接取分量。`map(\.x)`会退化成`map { $0[keyPath: \.x] }`，key path求值不被特化也不内联；加上每个`map`还要再分配一个中间数组，这里一共是5次全量遍历加5个临时数组。

`bounds-algorithms.md`是独立于上面临时计时的对照：取12只球三层选中带合计29484个顶点，两种算法先断言每只球的包围框逐位相同，再计时，原实现中位3.155ms、改后0.118ms，26.7倍。计时循环的结果被累加消费，避免被优化掉（第一次写的时候没消费，量出0.000ms，已修正）。

改动就是这一处，9行换3行。没有新增开关、缓存、哈希或框架，没有碰`selectionBand`的铺带算法、孔环、圆角扇形、通道max去重、4xMSAA与memoryless resolve、不同球的source-over顺序，也没有碰无选择帧的原单编码器路径。BalloonCore与资产未改。

## 三、前后实测

Apple M5 MacBook Air、16GB、macOS26.5.1，`swift test -c release`，1800×1800离屏，12只冻结选中球，4×MSAA，6帧预热加30帧记录。

| 指标 | 改前 | 改后 |
|---|---|---|
| CPU墙钟中位（选中帧） | 14.103ms | 3.411ms |
| GPU中位（选中帧） | 2.386ms | 0.602ms |
| GPU中位的5组散布 | 1.690到3.631ms | 0.592到0.604ms |
| 选中相对未选中的GPU增量 | 2.205ms | 0.160ms |
| mask准备CPU合计（12只球） | 10.381ms | 1.338ms |
| 其中世界包围框 | 8.945ms | 0.061ms |

`before-mask-subphases.md`与`after-mask-subphases.md`是mask准备内部的分解；带片生成（0.873到0.925ms）、每球`makeBuffer`（0.317到0.290ms）、mask pass编码（0.070到0.063ms）三项改前改后基本不变，动的只有包围框那一项。

改后GPU中位0.602ms；同构建同场景CPU墙钟中位14.103ms降至3.411ms，GPU中位2.386ms降至0.602ms。5组GPU中位为改前1.690到3.631ms、改后0.592到0.604ms。这里不能称20只球实测，也不能把父版本0.897ms作为可比性能结论。

长跑检查（`long-run-windows.md`）：选中与未选中各连续渲染600帧，每100帧一个窗口。选中六个窗口的GPU中位为0.674、0.618、0.606、0.601、0.603、0.601ms，未选中为0.139ms六次持平，没有随帧数增长。`prepareSelectionMask`每球每帧新建一个不复用的`MTLBuffer`（约0.29ms/帧）是真实存在的，但在600帧里没有表现出恶化，因此本轮不动它。第一次跑这个检查时最后两个窗口曾升到0.961与1.259ms，紧接着重跑不复现，是环境因素（无风扇机器上紧跟着前一轮重负载），记在这里以免后面有人只看到其中一次。

## 四、视觉未变

- `OutlineCornerJoinTests`14项、`SelectionOutlineTests`5项，共19项通过，0失败。日志`after-outline-corner-join.log`、`after-selection-outline.log`。
- 更强的一条：同一构建下改前与改后各生成一次七形状冻结选中图，七张PNG**逐字节相同**。包围框两种算法结果逐位相同，scissor与采样变换因此不变，像素必然不变，这一条是实际比对而不是推断。

## 五、顺带发现的一处不一致（不属于本主题，未改）

`data/investigations/selection-glow-seams/final/`里留档的七张`*-after-selected.png`，在本机用`659ef02`重新生成时对不上：文件大小不同，差异出现在图像数据里（treble第28877字节、notes第139字节），IHDR的900×900、8位、truecolor三项一致，所以不是元数据而是像素内容。改前改后两次重新生成彼此逐字节相同，说明这不是本次改动引起的，而是留档图与`659ef02`在本机的产出本来就有出入。19项固定像素回归仍然全绿，说明差异不在被钉住的那几个点上。没有继续追，也没有覆盖留档图。重现：

```
BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=<空目录> scripts/dev/test_fast.sh --filter DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing --scratch-path <scratch>
```

## 六、重跑入口

新增`Tests/BalloonSpaceTests/B17FrameCostBreakdownTests.swift`，全部用`BALLOON_B17_GPU_PROBE=1`门控，默认跳过，普通测试不受影响。各测试的输出路径由对应环境变量给出，默认只打印不写文件。

```
BALLOON_B17_GPU_PROBE=1 swift test -c release --scratch-path <scratch> --filter BalloonSpaceTests.B17FrameCostBreakdownTests
```

- `testProbeMedianStabilityAcrossRepeats`：重复5组加一组长采样，用来判断GPU中位本身能不能当判据。输出`BALLOON_B17_STABILITY_OUTPUT`。
- `testSelectedVersusUnselectedFrameCost`：同一批球选中与未选中的整帧GPU与CPU墙钟对照。输出`BALLOON_B17_COMPARE_OUTPUT`。
- `testBoundingBoxKeyPathVersusSingleLoop`：包围框两种算法先断言结果逐位相同再计时。输出`BALLOON_B17_BOUNDS_OUTPUT`。
- `testAttachmentTrafficCostOfSplittingMainTarget`：主目标拆pass的纯附件传输代价，与渲染器无关。输出`BALLOON_B17_SPLIT_OUTPUT`。
- `testSelectedFrameCostDoesNotGrowOverLongRun`：选中与未选中各600帧的窗口中位。输出`BALLOON_B17_LONGRUN_OUTPUT`。

19项直接回归：

```
scripts/dev/test_fast.sh --filter OutlineCornerJoinTests --scratch-path <scratch>
scripts/dev/test_fast.sh --filter SelectionOutlineTests --scratch-path <scratch>
```

## 七、合并后直接回归

合并后的产品改动在main上用独立scratch运行两轮`test_fast.sh`过滤：`OutlineCornerJoinTests`14项和`SelectionOutlineTests`5项，共19项通过。B17 GPU probe未设置`BALLOON_B17_GPU_PROBE`，默认跳过。日志与机器、构建信息见`merge-validation/README.md`。

## 八、边界

未跑全量测试，未启动主应用，未更新正式bundle，未做真实桌面验收，未push。物理、资产、BalloonCore与跨模块接口未变，复用冻结快照没有重跑物理。渲染器里用过的分阶段临时计时已还原，提交里只有包围框这一处改动。共享状态与决策文件未编辑，留给主代理合并时登记。
