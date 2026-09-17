# 合并记录：worktree-agent-af801c3e82eb162ef（节能第三批）→ main（工作树内，未提交）

- 合并目标：`git merge --no-commit --no-ff worktree-agent-af801c3e82eb162ef`（883a1ce，基于222db87）到 main 工作树（HEAD 6913b0b，决策199）。
- 未 `git commit`、未 push；已 `git add` 进索引，留给编排者提交。

## 1. 冲突与解决

起始 `git status --short`：仅 `Tests/BalloonCoreTests/RenderMeshTests.swift`（另一位 agent 在改，未碰）与未跟踪的
`data/investigations/rendermesh-kinks-regression/`（同一位 agent 的在制品，未碰），符合前置条件。

`git merge --no-commit --no-ff worktree-agent-af801c3e82eb162ef` 输出：

```
Auto-merging Sources/BalloonSpace/AppDelegate.swift
Auto-merging Sources/BalloonSpace/AppSettings.swift
Auto-merging Sources/BalloonSpace/Localization.swift
Auto-merging Sources/BalloonSpace/SettingsStore.swift
Auto-merging Sources/BalloonSpace/SettingsView.swift
Auto-merging Tests/BalloonSpaceTests/PersistenceAndIPCTests.swift
Automatic merge went well; stopped before committing as requested
```

**实测：没有一处产生冲突标记**（`grep -rn "^<<<<<<<\|^=======$\|^>>>>>>>"` 全仓库为空）。三方合并
（git 的默认策略）在全部预计冲突文件上都自动合并干净，原因是分支（节能批三）与 main 上两次提交
（决策198 图案批次6、决策199 IF-5 自定义气体）改动的是这几个文件里**文本上不重叠的区域**：

- `AppDelegate.swift`：节能批三加的字段/方法（`isOnBatteryPowerCached`、`applyRateSpecificActions`、
  `teardownWorldForRelease`/`reconfigureWorldAfterRelease`、`IOKit.ps` import 等）与决策198 的
  「图案配置…」菜单项（`openPatternSettings`，第1228/1924行）、决策199 的 `gasSpeciesInUse` 注入闭包
  （第1246行）落在文件的不同方法/不同行区间，git 三方合并按行对齐即可拼合，无需人工裁决。
  合并后菜单栏「节能模式」「使用电池时启用节能模式」（第1944/1945行）与「图案配置…」（第1924行）
  同时存在，`gasSpeciesInUse` 闭包完整（第1246-1249行）。
- `AppSettings.swift`：批三新增约47处 `energySaving*`/`powerSaving*` 字段与决策199 新增的
  `customGases: [CustomGas]`（第586行）及相关方法互不重叠，字段名逐个核对无重复声明。
- `SettingsStore.swift`/`SettingsView.swift`：批三的「节能模式」section（`SettingsView.swift`
  第390-420行）与决策199 相关内容互不重叠（决策199 的「自定义气体」一节实际落在未受本分支触碰的
  `SettingsTabs.swift`，不在冲突范围内，核对见下）。
- `Localization.swift`：两侧新增的 `L("...")` 三语词条互不重叠，自动合并。
- `Tests/BalloonSpaceTests/PersistenceAndIPCTests.swift`：决策198 加了5个用例（15→20），
  分支加了1个（15→16），合并后21个（15+5+1，逐位核对无用例被覆盖丢失）。

`data/perf/power-bench-2026-09-17.md`：无冲突，决策198/199 均未触碰此文件（`git diff 6913b0b
-- data/perf/power-bench-2026-09-17.md` 只显示分支追加的「第三批」小节，main 原有「第二批」小节
原样保留，两批小节都在）。

`Tests/BalloonSpaceTests/SettingsTests.swift`：**核对结果与任务提示略有出入**——`git diff 222db87
6913b0b -- Tests/BalloonSpaceTests/SettingsTests.swift` 为空，即决策198/199 实际未改动此文件
（决策199 提交信息里提到的"自定义气体"相关用例改动的是 main 上未受本分支触碰的其他文件）。
merge 后的41个用例＝分支自己新增的（35→41），无需与 main 侧内容合并，非冲突。

**结论：本次合并 0 处需要人工裁决的文本冲突**，全部由 git 三方合并自动完成；已额外做语义交叉核对
（见下），确认两侧功能（节能第三批设置项/菜单栏 + IF-5 自定义气体 + 决策198 图案菜单）在合并结果里
共存、无字段被覆盖丢弃。

## 2. 语义核对（人工，非 git 自动判定）

- `grep -n "节能模式\|使用电池时启用节能模式\|图案配置\|gasSpeciesInUse\|fixupOverlayIndices"
  Sources/BalloonSpace/AppDelegate.swift`：菜单栏两项节能入口、「图案配置…」菜单项、
  `gasSpeciesInUse` 注入闭包、`fixupOverlayIndices` 均在。
- `AppSettings.swift`：`customGases` 与 `energySaving*`/`powerSaving*` 字段并存；
  按变量名去重检查（`grep -oE "var [a-zA-Z0-9_]+" | sort | uniq -c`）未发现同作用域重复声明
  （仅不同 struct 里同名字段如 `name`/`red`/`green`/`blue`，正常）。
- `SettingsTabs.swift`（决策199「自定义气体」一节所在文件）未被本分支触碰
  （`git diff 6913b0b -- Sources/BalloonSpace/SettingsTabs.swift` 为空），完好无损。

## 3. 构建

`swift build --disable-sandbox --scratch-path .build-agent-z2 --jobs 4`：**EXIT 0**，
仅 `RenderPreview.swift:356`（`id`未使用）既有告警，与本次改动无关（历史遗留）。

## 4. 测试套件结果（全部实测）

### 4.1 应用层全套 `--filter BalloonSpaceTests`

一次跑完：**Executed 284 tests, with 0 failures (0 unexpected) in 205.402 seconds**
（超过任务预期的260+，含分支264 项减去与main合并调整后的净增量、决策198/199 新增用例等）。
`FullscreenCornerAreaTests` 按既有行为把实测数据写回 `data/perf/fullscreen-corner-area-2026-09-17.md`，
已用 `git checkout -- 该文件` 还原，未纳入索引。

### 4.2 核心层 `--filter 'WorldTests|LegacyPhysicsWorldTests|ContactTests|GasRegistryTests'`

一次跑完：

| 套件 | 执行 | 失败 | 秒 |
|---|---|---|---|
| ContactTests | 4 | 0 | 0.239 |
| GasRegistryTests | 9 | 0 | 0.725 |
| LegacyPhysicsWorldTests | 5 | 0 | 0.001 |
| WorldTests | 13 | 0 | 20.308 |
| WorldTests+Legacy 合计 | 18 | 0 | — |
| 本次核心套件合计 | 31 | 0 | 21.273 |

### 4.3 参考对照 A 到 E（实测，非推测）

流程：`python3 scripts/dev/amalgamate.py --harness scripts/dev/harness_main.swift`
（直接读工作树 `Sources/BalloonCore/*.swift`；本分支未触碰 `Sources/BalloonCore`，
`git diff 6913b0b -- Sources/BalloonCore` 为0行差异，故合并态与main HEAD的BalloonCore逐字节相同）
→ `swiftc -O amalgam.swift -o kernel_ref`（16.7秒，仅历史遗留的`t0`未使用告警）
→ `./kernel_ref A B C D E --time`（EXIT 0）
→ Python 规范化（剔除`elapsedSeconds`，`json.dumps(sort_keys=True, separators=(',',':'))`）计算md5。

- md5：**`5f3d81379cfd2a76207b7d702f27de96`** —— 与任务给出的基线**逐位相同**（实测确认，
  非仅凭"分支未碰BalloonCore"的推测）。
- `compare_reference.py raw_output.json data/tests/swift-reference-run-2026-09-17.json`：
  **判定：全部通过**（0 failures）。
- `data/tests/amalgam.swift`（仓库内既有文件）未受影响，`git status` 对其无变化。

### 4.4 `--power-bench`

按任务要求未重跑。

## 5. 索引状态（`git status --short`，供编排者提交前核对）

已 `git add` 进索引（第一列 M/A，均由本次合并产生）：

```
M  Sources/BalloonSpace/AppDelegate.swift
M  Sources/BalloonSpace/AppSettings.swift
M  Sources/BalloonSpace/BalloonRenderer.swift
M  Sources/BalloonSpace/LayerManager.swift
M  Sources/BalloonSpace/Localization.swift
M  Sources/BalloonSpace/PowerGovernor.swift
M  Sources/BalloonSpace/SettingsStore.swift
M  Sources/BalloonSpace/SettingsView.swift
A  Tests/BalloonSpaceTests/FullscreenPauseEvaluatorTests.swift
M  Tests/BalloonSpaceTests/PersistenceAndIPCTests.swift
M  Tests/BalloonSpaceTests/PowerGovernorTests.swift
M  Tests/BalloonSpaceTests/SettingsTests.swift
A  data/investigations/power-saving-batch-3/README.md
A  data/investigations/power-saving-batch-3/power-bench-release-run.log
A  data/investigations/power-saving-batch-3/swift-test-balloonspacetests.log
M  data/perf/power-bench-2026-09-17.md
```

**未处理、需要编排者知悉的意外情况**：`PROJECT_STATUS.md` 在本次任务过程中出现**未暂存**的
修改（第一列为空、第二列 M），内容是一份 2026-09-18 的「交接状态」大段落（提到"决策180到200"
"1.0.0正式版"），与本次任务（节能批三合并）无关，**不是本次合并产生、也未被本次任务触碰或暂存**——
推测是同一工作树里另一个并发进程/会话写入的（任务说明里提到"另有一路轻负载"）。已确认它没有被
`git add`，不会随本次合并一起进入索引；按任务文件归属限制（"不要碰...PROJECT_STATUS.md"）未做任何
处理，原样留给编排者判断。

其余 `git status` 里不属于本次任务的条目（原样未碰）：
`Tests/BalloonCoreTests/RenderMeshTests.swift`（unstaged M，另一位agent在制品）、
`data/investigations/rendermesh-kinks-regression/`（未跟踪，同一位agent在制品）。

本次任务新产生的原始日志（未跟踪，留给编排者决定是否一并提交）：
`data/investigations/power-saving-batch-3/{merge-build.log, swift-test-app-full.log,
swift-test-core.log, merge-into-main.md（本文件）}`。

## 6. 未完成事项

无。任务清单第1到5步全部完成：冲突核对（0处需人工裁决）、构建、应用层全套、核心层四套件、
A-E参考对照（实测确认逐位不变）、`FullscreenCornerAreaTests`写回文件已还原。
