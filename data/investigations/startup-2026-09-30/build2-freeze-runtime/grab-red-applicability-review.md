# 后层抓取修正对数学red结果的适用性审查

日期：2026-09-30。只读审查，没有运行测试、构建或修改源码。

## 核对结果

`math-source-delta.json`记录8个数学源中7个逐字节不变，唯一变化为产品World实现中的一个新增`setGrabPromotedLayer`方法；原有方法字节未变。对原型副本`data/investigations/rehaul-2026-09/behavior-prototype/World.swift`作同样核对：相对e23b6e9的完整差异只有这段新增方法，移除它后与基线文件逐字节一致。当前SHA为`b35c3ce9…8a29e6e`，基线SHA为`c6c32090…5281c6a`，所以旧337项结果绑定的World.swift哈希不等于当前哈希，不能称旧337项当前哈希一致。

red_runner.py的Standalone源清单由4个CORE源、存在时的`P3RetreatController.swift`和`BoundedIslandExecutor.swift`、以及7个EXTRA源组成，共13源；清单包括原型`World.swift`、`WorldTests.swift`、`probe/AssetAdapter.swift`和其他原型适配器。全仓搜索新增方法名后，原型目录中只出现World.swift的方法声明，没有Standalone `WorldTests`、`AssetAdapter`或其他原型文件的调用；调用方只在产品`Sources/BalloonWorld2/World2FixedScene.swift`。旧方法未改，登记表`phase3-integration-bfd-2026-09-24/math/red-registry.tsv`当前SHA为`101846ecc1e44c9f4c67d9fb658a5434114c1c0a1ea7cd60248902a4e631c2c6`，工作树无该登记表差异。新增方法不在旧数学门执行路径中，登记变异及门定义也未变。

## 证据边界和建议

旧数学证据见`data/investigations/island-parallel-2026-09-30/full-fast-20260930-29b328d/run-summary.json`、`rc24-corrected-20260930-29b328d/run-summary.json`及`full-red-current-summary.json`，详细复核见同目录`full-red-review.md`。原完整选择337项记录335项命中，RA21未命中、RC24编译错误；RC24随后独立修正重跑命中。合并证据为336/337，唯一未达RA21。它不是一次337/337全过，也不是当前源码哈希完全一致的运行。

因此不建议仅因`World.swift`整体哈希变化而盲目重跑337个独立数学红控。Standalone实际调用路径、旧方法和登记表未变，可继续把原结果作为独立数学门的历史证据，条件是后层抓取修复由当前产品Release/World2门另行覆盖并通过。当前`World2FixedScene`确实调用新增方法，`FixedSceneFrameTests`新增后层抓取行为门；这批Release结果尚须单独确认。若Standalone源清单内出现对新方法的调用、任一旧方法或登记门差异，或产品抓取门未覆盖修复，则应补跑受影响门；需要证明完整当前数学源码集合时再重跑全337项。
