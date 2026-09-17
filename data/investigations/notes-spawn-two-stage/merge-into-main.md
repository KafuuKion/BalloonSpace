# 合并记录：worktree-agent-aa0b1b1c3db90515e → main（工作树内，未提交）

- 合并目标：`git merge --no-commit --no-ff worktree-agent-aa0b1b1c3db90515e`（15b465a，基于 ba19a18）到 main 工作树（HEAD 9ea0bd5，决策195）。
- 未 `git commit`、未 push；冲突解决后的文件已 `git add` 进索引，留给编排者提交。

## 1. 冲突与解决

`git status` 起始状态：仅 `Sources/BalloonSpace/*`（另一位 agent）有未提交改动加一个未跟踪的 `OverlayCanvasView.swift`；`Sources/BalloonCore/`、`scripts/dev/`、`Tests/BalloonCoreTests/` 干净，符合前置条件。

`git merge --no-commit --no-ff` 报 2 个文件冲突：

### Sources/BalloonCore/PhysicsWorld.swift（1 处冲突，约第1015行）

冲突双方：
- HEAD（决策195）：`BalloonInstance(id:shape:color:body:gas:)` + 单独一行 `inst.decor = decor`。
- 分支（15b465a）：`BalloonInstance(id:shape:color:body:gas:bornAt: simTime)`。

`BalloonInstance` 的 `decor` 是可写属性（默认 `.none`），`bornAt` 是 init 的默认参数（默认 0），两者互不冲突。解法：保留分支的 `bornAt: simTime` 初始化调用，其后照常追加 `inst.decor = decor`：

```swift
let inst = BalloonInstance(id: nextID, shape: shape, color: color, body: soft, gas: gas, bornAt: simTime)
inst.decor = decor
```

`spawnQueue`／`apply`／`spawn`／`makeSnapshot` 里 decor 透传的其余改动（main 决策195那批）与 `spawnPosition` 返回 `(center, fits)`、`spawnFitWatchFramesRemaining`、`applySpawnSelfIntersectionWatch`（分支）在文本层面不重叠，被 git 自动合并，未出现冲突标记，人工核对过（`grep -n "decor\|spawnQueue\|spawnPosition\|makeSnapshot"`）字段与调用点均在。

### Sources/BalloonCore/RetreatStateMachine.swift（1 处冲突，约第172行，`observeRetreated`）

冲突双方：
- HEAD（决策194）：`maxOverlap` 默认 `RetreatStateMachine.squeezeReleaseMaxOverlap`；重叠比在函数体内联计算（未抽 helper）；未检查 `isSpawnedBehind`。
- 分支：`maxOverlap` 默认 `0`；改用抽出的 `overlapRatio(...)` helper；多检查 `|| isSpawnedBehind`（新增的「出生装不下」退避状态，返回判据不应把这条一起解除）。

`overlapRatio` helper 与 `isSpawnedBehind`／`observeSpawnBehindRelease` 是分支新增、main 未曾有；决策194 只改了默认门限常量。两边意图并存，解法：用分支的 helper 调用与 `isSpawnedBehind` 判断，但默认门限沿用决策194 的 `RetreatStateMachine.squeezeReleaseMaxOverlap`（而不是分支的字面量 `0`）：

```swift
public mutating func observeRetreated(windows: [WindowObstacle], boundingBox: BoardRect,
                                      maxOverlap: Double = RetreatStateMachine.squeezeReleaseMaxOverlap) -> Bool {
    if !isRetreated || isCrowded || isCovered || isCrushed || isSpawnedBehind { return false }
    if overlapRatio(windows: windows, boundingBox: boundingBox,
                    include: { self.blockerIDs.contains($0.id) }) > maxOverlap { return false }
    finishRetreat()
    return true
}
```

`observeCrushRelease`、`observeSpawnBehindRelease` 未在冲突范围内，自动合并保留分支原样（两处仍显式传 `PhysicsWorld.crushReleaseMaxOverlap`，与 `observeSpawnBehindRelease` 注释「口径与 observeCrushRelease 完全一致」自洽）。

`Sources/BalloonCore/WorldSnapshot.swift`、`WorldCommand.swift`、`BalloonDecor.swift`：分支自 ba19a18 起未触碰，无冲突，保持 main（决策195）版本不变（`git diff HEAD` 核对为空）。

`scripts/dev/notes_spawn_main.swift`：无冲突，自动合并（分支的 `--no-spawn-behind`／`--no-born-ramp` 开关落地）。

## 2. 决策194 接线（随本次合并一并落地）

`docs/development-guide.md` 194节末尾登记的「产品路径接线待落」：`PhysicsWorld` 里 `observeRetreated` 调用点原显式传 `PhysicsWorld.crushReleaseMaxOverlap`，改传 `RetreatStateMachine.squeezeReleaseMaxOverlap`；`observeCrushRelease`（及新增的 `observeSpawnBehindRelease`）调用点不动，仍传 `crushReleaseMaxOverlap`。

同时删掉 `PhysicsWorld.crushReleaseMaxOverlap` 声明后那段过时注释「『挤压』这一条退避的返回门限，也用同一个重叠比例……两条退避的语义本来就一样」（该说法已被决策194 的独立常量取代）。

## 3. 构建验证

`swift build --disable-sandbox --scratch-path .build-agent-w --jobs 3 --target BalloonCore`：EXIT 0，仅既有 `ContactSolver.swift:410` 的 `t0` 未使用告警（与本次改动无关，历史遗留）。

## 4. 参考对照 A 到 E（隔离快照）

流程：`git archive HEAD` 展开到 scratchpad（`merge-snapshot/`），覆盖 `Sources/BalloonCore/{PhysicsWorld,RetreatStateMachine,WorldSnapshot,WorldCommand,BalloonDecor}.swift` 为工作树合并后的版本，`amalgamate.py --harness harness_main.swift` → `swiftc -O` → `./kernel_ref A B C D E --time`。

- 规范化（`json.dumps(sort_keys=True, separators=(',',':'))`，去掉 `elapsedSeconds`，与决策181/193/pattern-batch-4 同一口径）md5：**`5f3d81379cfd2a76207b7d702f27de96`**。
- 用同一规范化对仓库基线 `data/tests/swift-reference-run-2026-09-17.json` 计算，同样是 `5f3d81379cfd2a76207b7d702f27de96`——**逐位相同**。
- `compare_reference.py`：`failures=0`，68 项全过，报告与 `data/tests/p1-reference-comparison.md` 一致。
- 注：任务文本给的 `bdcf5a12deee0385682f45ed7305dacd` 是「文本剔除」口径的基线值（决策180/187/190/191/192/194 与 notes-spawn-two-stage README 用的是这一套），与本次用的 `json.dumps` 口径不是同一字符串，但两者历史上已确认对应同一份基线数据（decision-181 与决策193 均有此说明）。本次两种口径都未跑出分歧迹象，仅报告了 `json.dumps` 口径下的自证结果。

## 5. notes_spawn_main 抽查（合并后内核，band 0.82 与 0.92）

`amalgamate.py --harness scripts/dev/notes_spawn_main.swift`（用合并后的核心文件）→ `swiftc -O` → 二进制跑 `--scene band:0.82/0.92 --frames 600 --quiet`：

- band 0.82：首次交错「帧-1（0对）」= 从不；尾段60帧均值交错 0.00。
- band 0.92：首次交错「帧-1（0对）」= 从不；尾段60帧均值交错 0.00。

与分支 README 记录的「改后」数字（从不 / 0.00）一致。

## 6. 测试套件结果

见下方按套件更新（执行数 / 失败数 / 秒）；原始 stdout 见对应 `/tmp/*.log`（会话临时文件，未拷回仓库）。

### 插曲：CoveredScreenTests 首次整套跑崩溃，定位为资源竞争而非回归

第一次 `swift test --filter CoveredScreenTests`（9项）跑到第5项
`testOrdinaryWindowCoverageSquashesButDoesNotRetreat` 时进程崩溃退出（EXIT 1，日志无崩溃堆栈，
只有 swift-testing runner 打出「0 tests in 0 suites passed」）。当时 `ps aux` 显示另一位 agent
（worktree `agent-a9d7a16537d6635b2`）正并发跑一个覆盖 `WorldTests/SurfaceForceTests/ContactTests/
SettingsTests/PersistenceAndIPCTests/ContextMenuTests/InputRouterTests/CustomGasTests` 等一大批用例
的 `swift test`，同一台 16 GB 机器上双方叠加负载。**单独重跑**该用例（`--filter
CoveredScreenTests/testOrdinaryWindowCoverageSquashesButDoesNotRetreat`）在其余重负载还没退出时
干净通过（454.4 秒，0 失败），随后确认另一位 agent 的重型跑批已经结束、系统只剩零星轻量测试进程，
再完整重跑一次全部9项——结果见下表。**结论（实测支持）：崩溃是资源竞争下的假阳性，不是本次合并引入的回归**——单测隔离通过（454.4秒）后，
确认另一位 agent 的重型跑批已结束，完整重跑 `CoveredScreenTests` 全部9项：**9 执行、0 失败，899.3 秒**。

### 套件结果汇总（实测）

| 套件 | 执行 | 失败 | 秒 |
|---|---|---|---|
| CoveredScreenTests | 9 | 0 | 899.3 |
| SpawnFitTests | 6 | 0 | 6.1 |
| SubstepCapTests | 3 | 0 | 4.0 |
| SqueezeReleaseThresholdTests | 2 | 0 | 8.2 |
| RetreatCoverageTests | 5 | 0 | 19.8 |
| ContactTests | 4 | 0 | 0.2 |
| WorldTests | 13 | 0 | 20.1 |
| LegacyPhysicsWorldTests | 5 | 0 | 0.001 |
| WorldTests+Legacy 合计 | 18 | 0 | — |
| SurfaceForceTests | 13 | 0 | 50.0 |
| FrameDisplacementCapTests | 6 | 0 | 228.1 |
| NeckRootStretchTests | 1 | 0 | 19.4 |
| AssetRuntimeTests | 2 | 0 | 149.5 |
| DragBrakeOrientationTests | 2 | 0 | 0.094 |

核心（不含 CoveredScreenTests）合计 62 项、0 失败、505.4 秒。
| AssetRuntimeTests | 2 | 0 | 149.5 |
| DragBrakeOrientationTests | 2 | 0 | 0.094 |
| FrameDisplacementCapTests | 6 | 0 | 228.1 |
| NeckRootStretchTests | 1 | 0 | 19.4 |
| SurfaceForceTests | 13 | 0 | 50.0 |
| **应用层** PersistenceAndIPCTests | 15 | 0 | 6.0 |

全部套件合计（不重复计 WorldTests+Legacy 的合计行）：CoveredScreenTests 9 + 核心其余62 + 应用层15 = **86 项，0 失败**。
应用层 `PersistenceAndIPCTests` 一次构建即通过（`BalloonSpaceTests` target 编译无错误），未触发「另一位 agent 半成品导致编不过，重试」的分支。

## 7. 索引状态（`git status --short`，供编排者提交前核对）

本次合并与决策194 接线涉及的、已 `git add` 进索引的文件（第一列为 `M`/`A`）：

```
M  Sources/BalloonCore/PhysicsWorld.swift
M  Sources/BalloonCore/RetreatStateMachine.swift
A  Tests/BalloonCoreTests/SpawnFitTests.swift
A  Tests/BalloonCoreTests/SubstepCapTests.swift
A  data/investigations/notes-spawn-two-stage/README.md
A  data/investigations/notes-spawn-two-stage/raw/**（共74个文件，来自分支 5c33263/15b465a 的实验原始数据）
M  scripts/dev/notes_spawn_main.swift
```

其余 `git status` 里第一列为空、第二列为 `M`/`??` 的条目（`Sources/BalloonSpace/*`、
`Tests/BalloonCoreTests/RenderMeshTests.swift`、`Tests/BalloonSpaceTests/ContextMenuTests.swift`、
`Tests/BalloonSpaceTests/OverlayEditorTests.swift`、`data/investigations/pattern-batch-5/`、
`data/investigations/rendermesh-kinks-regression/`）是另一位 agent 在同一工作树里的在制品，
本次任务未触碰、未暂存。`data/investigations/notes-spawn-two-stage/merge-into-main.md`（本文件）
是本次新增的记录文件，未跟踪、未暂存，留给编排者决定是否一并提交。

## 8. 未完成事项

无。任务清单里的合并、决策194 接线、构建、全部指定测试套件、A-E 参考对照、notes_spawn_main 抽查均已完成且全绿。
未做但值得一提：只验证了 band 0.82/0.92 两档（任务要求的范围），未扩大到分支 README 记录的其余场景
（0.63/0.90/tiles/full/band95 等）；如需更大范围回归，可参照 `data/investigations/notes-spawn-two-stage/README.md`
§2 的场景列表重跑。
