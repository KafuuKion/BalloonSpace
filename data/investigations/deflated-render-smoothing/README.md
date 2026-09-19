# A7放气态运行时轮廓平滑调查

## 结论

旧`DeflatedSilhouetteAliasingTests`只量`asset.keyframes.deflated`，因此没有覆盖「标准态气球经`PhysicsWorld`放空并稳定后」的运行时形变。此前`deflated_main --kink`已量过另一套运行时折角口径，本次保留其成果并补齐实际生产渲染前后的同口径对照。本次在HEAD`d58af7c51e7cc68ca6209c7d4f779d29d22da561`复现后，`treble`运行时物理轮廓的转角符号交替率为0.6806，当前生产预平滑后仍为0.5694；`round`从资产未充气形态的0.0833升到运行时0.4375，预平滑后仍为0.2917。两者都证明锯齿在进入Catmull-Rom细分前已经存在，现有2遍、权重0.35的渲染预平滑不足。A7应作用于渲染用的快照副本，并在生成内部点与面内法线前处理边界；仅修改细分插值不能消除该问题。

现有预平滑还使`treble`填充面积从0.004098892m²降到0.003914177m²，减少4.51%。后续候选必须逐环恢复面积，并固定气嘴与接触点，否则即使交替率降低，也会同时缩小复杂形状或移动物理接触位置。

## 口径

每个形状先用`PhysicsWorld`从标准态稳定240帧，再执行`.toEmpty`并推进480帧。重力、球皮漏气、气嘴漏气关闭，随机种子固定为7，步长为1/60s。最终`fillRatio`均为0。七个形状分别独立建世界，不存在球间接触或窗口接触。

本次记录三层轮廓。第一层「物理轮廓」直接取最终`BalloonSnapshot.vertices`。第二层「生产预平滑」先用`BalloonMeshBuffers.build`生成渲染副本，再按当前生产参数做2遍、权重0.35的拉普拉斯预平滑，跳过`asset.nozzle.vertices`。这一层与物理轮廓顶点数相同，是后续A/B的主比较。第三层「最终细分」再按当前2级Catmull-Rom细分生成实际渲染边界，顶点数扩大4倍，因此交替率只用于描述最终图形，不能与前两层直接声称同口径改善。

「转角符号交替率」按每个环独立闭合，统计相邻转角叉积符号不同的顶点数占该环顶点总数的比例，再跨环汇总。「平均/最大转角」是相邻边绝对夹角，单位为度。「面积」按外环绝对面积相加、孔环绝对面积相减，单位为m²。

## 历史数字与本次实测

历史数字来自`data/investigations/outline-and-silhouette-aliasing/README.md`的资产关键帧表，不是运行时结果。旧函数把`positions`整段视为一个闭环，`donut`的外环与孔环连接处也被当成相邻边，因此历史`donut`为0.0972。本次按真实环分别闭合后，同一资产关键帧为0.0833。其他六形状与历史数字一致。

| 形状 | 历史资产未充气交替率 | 本次资产未充气交替率（逐环） | 本次运行时物理交替率 | 本次生产预平滑交替率 | 本次最终细分交替率 |
|---|---:|---:|---:|---:|---:|
| bunny | 0.4375 | 0.4375 | 0.3542 | 0.1042 | 0.0885 |
| rabbit-cookie | 0.2292 | 0.2292 | 0.2083 | 0.1667 | 0.0807 |
| heart | 0.1250 | 0.1250 | 0.1458 | 0.1042 | 0.0677 |
| round | 0.0833 | 0.0833 | 0.4375 | 0.2917 | 0.0911 |
| donut | 0.0972 | 0.0833 | 0.0694 | 0.0417 | 0.0295 |
| notes | 0.1042 | 0.1042 | 0.2083 | 0.1250 | 0.0703 |
| treble | 0.1111 | 0.1111 | 0.6806 | 0.5694 | 0.1979 |

`bunny`和`rabbit-cookie`的运行时交替率低于各自资产关键帧，但肉眼仍能看到折线；`round`和`treble`则相反，运行时求解后新增了资产表没有暴露的高频交替。`treble`是最强复现，后续候选优先用其已保存快照调参，其他六形状用于末验。

## 七形状改前量化

| 形状 | 物理平均/最大转角(°) | 生产预平滑平均/最大转角(°) | 物理面积(m²) | 生产预平滑面积(m²) | 最终细分面积(m²) | 预平滑/物理面积 |
|---|---:|---:|---:|---:|---:|---:|
| bunny | 18.30/96.34 | 12.21/96.34 | 0.004520273 | 0.004501598 | 0.004505928 | 0.995869 |
| rabbit-cookie | 15.00/150.54 | 13.88/150.54 | 0.004183002 | 0.004158240 | 0.004163761 | 0.994080 |
| heart | 11.82/131.40 | 10.52/131.40 | 0.003964990 | 0.003949314 | 0.003953367 | 0.996046 |
| round | 19.48/129.50 | 8.80/129.50 | 0.003984332 | 0.003972441 | 0.003976077 | 0.997016 |
| donut | 7.74/124.67 | 7.56/124.67 | 0.004377306 | 0.004373148 | 0.004375249 | 0.999050 |
| notes | 19.12/167.18 | 15.69/167.18 | 0.003904939 | 0.003864236 | 0.003875390 | 0.989577 |
| treble | 113.40/179.58 | 40.23/169.41 | 0.004098892 | 0.003914177 | 0.003929675 | 0.954935 |

最大转角在多数形状上由跳过平滑的气嘴顶点决定，所以最大值不降不表示主体没有变化。平均转角和同顶点数交替率共同反映主体折线变化。`treble`预平滑后的平均转角虽从113.40°降到40.23°，交替率仍为0.5694，离屏图仍可见连续锯齿；这是现有平滑强度不足的直接证据。

## 证据文件

`baseline/metrics.tsv`是完整数值源，含资产关键帧、运行时物理、生产预平滑、最终细分的交替率、平均和最大转角、面积、面积比、顶点数与`fillRatio`。`baseline/{shape}-runtime-snapshot.json`保存七个最终运行时快照，后续候选可直接复用，不需要重复模拟物理。`baseline/{shape}-physical-outline.csv`、`baseline/{shape}-render-smoothed-outline.csv`与`baseline/{shape}-render-subdivided-outline.csv`保存三层有序轮廓。`baseline/{shape}-runtime-deflated.png`是900×900、4×MSAA、未选中、无窗口接触的实际离屏渲染基线。`baseline/test-run.log`是本次成功执行日志。

探针在`Tests/BalloonSpaceTests/DeflatedRenderSmoothingInvestigationTests.swift`。它默认跳过，只有`BALLOON_A7_BASELINE=1`时执行；输出目录由`BALLOON_A7_OUTPUT`指定，未指定时写系统临时目录，避免普通测试覆盖本调查基线。

## 机器、构建与复现

- 机器：MacBook Air，Apple M5，10核（4性能核、6能效核），16GB内存
- 系统：macOS26.5.1（25F80）
- 工具链：Xcode26.6（17F113），Apple Swift6.3.3
- Git：`d58af7c51e7cc68ca6209c7d4f779d29d22da561`
- 构建：SwiftPM debug，隔离scratch`/private/tmp/balloon-a7-baseline-build`
- 结果：1项测试，0失败，118.553s

```bash
BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=~/Documents/Dev/BalloonSpace/data/investigations/deflated-render-smoothing/baseline swift test --disable-sandbox --scratch-path /private/tmp/balloon-a7-baseline-build --filter DeflatedRenderSmoothingInvestigationTests/testRuntimeDeflatedBaselineForSevenShapes
```

本机沙盒禁止Swift写`~/.cache/clang/ModuleCache`，首次沙盒内构建因此在编译manifest前失败；成功日志来自同一命令的沙盒外执行。该权限错误没有进入测试过程，也不表示产品或探针失败。

## 实现与选择

生产路径在原有2遍、权重0.35的预平滑之后，按`regionShape`的放气强度追加低通。固定快照上比较2、6、12遍后选择6遍：它是第一档同时满足`treble`同顶点数交替率不高于0.20、面积误差不高于0.5%的候选；12遍的交替率收益仅0.0139，且面积误差略高，因此没有继续增加遍数。

| 附加低通遍数 | `treble`同顶点数交替率 | 面积相对误差 |
|---:|---:|---:|
| 2 | 0.2917 | 0.000120 |
| 6 | 0.1667 | 0.000054 |
| 12 | 0.1528 | 0.000084 |

候选单测中的`treble`面积误差0.000054先把`Float`坐标逐点转成`Double`再计算鞋带面积；七形状调查表中的0.000044先做`Float`乘减再转成`Double`累加。两者读取同一生产几何，差值来自浮点运算顺序与精度，分别保留原始日志和原始表的实测值。

实现只修改渲染快照副本。每个环在低通后沿鞋带面积梯度恢复面积，边界差量通过资产已有的均值坐标传给内部点，并按新三角形重算面内法线。气嘴与`contactNormals`对应顶点在附加低通中固定；旧2遍预平滑仍只跳过气嘴，因此接触点保留A7接入前预平滑后的实际位置。A7强度为0时直接保留旧顶点和旧描边输入；强度趋近0时附加位移与法线混合连续趋近旧输出。选中态描边改用平滑后最终有序细分边界，填充与描边不再使用两套轮廓。

## 七形状实现后量化

下表复用`baseline/*-runtime-snapshot.json`，没有重跑物理。「改前/改后交替率」都取细分前同一原边界顶点数；「最终描边」单列细分后口径。面积误差以运行时物理轮廓为分母。

| 形状 | 改前交替率 | 改后交替率 | 最终描边交替率 | 改前/改后平均转角(°) | 面积误差 | 翻转三角改前/改后 |
|---|---:|---:|---:|---:|---:|---:|
| bunny | 0.1042 | 0.1458 | 0.0729 | 12.21/11.21 | 0.000001 | 0/0 |
| rabbit-cookie | 0.1667 | 0.1458 | 0.0859 | 13.88/12.66 | 0.000003 | 0/0 |
| heart | 0.1042 | 0.1042 | 0.0469 | 10.52/10.01 | 0.000023 | 0/0 |
| round | 0.2917 | 0.0833 | 0.0286 | 8.80/8.21 | 0.000045 | 0/0 |
| donut | 0.0417 | 0.0417 | 0.0191 | 7.56/7.44 | 0.000014 | 0/0 |
| notes | 0.1250 | 0.0833 | 0.0547 | 15.69/13.82 | 0.000004 | 4/4 |
| treble | 0.5694 | 0.1667 | 0.0938 | 40.23/14.80 | 0.000044 | 36/11 |

`bunny`同顶点数交替率从0.1042升到0.1458；本次量具没有保存逐点角度明细，因此不对该单项上升作原因推断。同期平均转角从12.21°降到11.21°，最终实际描边交替率从改前0.0885降到0.0729，离屏图没有恶化。其他六形状的同顶点数交替率均下降或持平。七形状面积误差最高0.000045，运行时翻转三角没有增加；`treble`从36个降到11个。像素边缘过渡均值没有低于改前90%，变异系数增量均不超过0.10。

完整数字在`after/metrics.tsv`。`after/{shape}-before.png`与`after/{shape}-after.png`是未选中态A/B，`after/{shape}-after-selected.png`走实际选择描边路径。`treble`改前连续锯齿在改后明显消失，轮廓面积与整体形状保留；七形状选择描边均跟随最终平滑轮廓。

选择描边目检发现外侧辉光在凹角、气嘴及`treble`孔内仍有局部三角扇形接缝。为判断来源，另以同一冻结快照和`additionalIterations=0`生成`after/treble-before-selected.png`与`after/notes-before-selected.png`。改前`treble`在孔内、外轮廓凹角和气嘴周围已有更密集、更大范围的同类接缝；改前`notes`也在内凹角和右侧气嘴处存在，改后位置相同且范围缩小。该现象是既有选择描边/辉光网格在尖锐转角的表现，A7没有新增或放大，因此本次不修改描边算法。

## 红绿与定向回归

正式红绿使用同一个生产接口`BalloonRenderer.prepareGeometry`和同一份冻结`treble`运行时快照。接入修复前，交替率0.569444超过0.20，面积误差0.045261超过0.005，2项断言失败，见`implementation/formal-red.log`。`implementation/red.log`只是在产品接口抽取前读取静态CSV的量具诊断，不作为正式改前红证据。接入后同一生产接口3项测试全部通过：锯齿与面积门禁、标准态和极限态旧输出逐顶点相等、气嘴与接触点不发生附加移动，见`implementation/green.log`。

七形状离屏末验1项测试、0失败，见`implementation/after-investigation.log`。最终9个相关套件经`test_fast.sh`执行58项测试、0失败；第二层实际0项，未误跑6个窗口套件。正式日志为`implementation/regression-test-fast.log`、`implementation/regression-layer1.log`与`implementation/regression-layer2.log`。首次运行的产品测试已全部通过，但脚本汇总文字因3处Bash3变量边界报`unbound variable`；原终端尾部与修复范围保存在`implementation/runner-summary-error.log`。脚本覆盖的3份`data/tests/test-fast-2026-09-19*.log`已恢复为运行前内容。

```bash
BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=~/Documents/Dev/BalloonSpace/data/investigations/deflated-render-smoothing/after swift test --disable-sandbox --scratch-path /private/tmp/balloon-a7-baseline-build --filter DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing
scripts/dev/test_fast.sh --scratch-path /private/tmp/balloon-a7-regression-build --filter DeflatedRenderSmoothingTests --filter RenderMeshTests --filter DeflatedSilhouetteAliasingTests --filter OutlineCornerJoinTests --filter SelectionOutlineTests --filter PatternUVStabilityTests --filter OverlayPlacementTests --filter MaterialTests --filter EDRHighlightTests
```
