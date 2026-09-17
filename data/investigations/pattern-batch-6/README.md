# 图案批次6：菜单与收尾（原始记录）

- 依据：`docs/pattern-overlay-design.md` §9 批次6、§11 Q49；`docs/development-guide.md` 决策195/197
  （批次6要接的口）、决策165（IF-6同类先例）、决策158（菜单栏三级结构）。
- 分支：main，起点 `222db87`。锁屏环境，未开窗口、未截屏；菜单只验编译与行为（`ContextMenuTests`）。

## 1. IF-8 登记（新增接口变更请求）

**IF-8：`WorldCommand.setDecor(id: BalloonID, decor: BalloonDecor)`。**

- 动机：批次5把叠加位上移/下移/置顶/置底做成了纯配置编辑，不会修正已出生气球`decor.slots`里的
  下标（方案§5.3记过的风险，决策197明确留给批次6）；同时右键菜单「更换图案」也需要一个能改动
  已出生气球`decor`的落点。
- 形态：与`setColor`同一口径——`PhysicsWorld.apply(_:)`只做`instance(id)?.decor = decor`，不解析、
  不校验、不参与物理，走`Codable`（`balloonctl`的IPC要用）。
- 落点：`Sources/BalloonCore/WorldCommand.swift`（case定义与文档注释）、
  `Sources/BalloonCore/PhysicsWorld.swift`（`apply(_:)`分派，在`setColor`分支之后追加3行）。
- 验证：`testSetDecorCommandCodecRoundTrip`（Codable往返）、
  `testSetDecorReplacesDecorWithoutAffectingPhysics`（与不发这条命令的对照世界逐位比较，证明除了
  目标球的`decor`字段，其余状态包括物理量都不受影响）、
  `testSetDecorIgnoresUnknownBalloonID`（未知id静默忽略，不崩）。
- 参考对照A到E：在隔离快照里只覆盖`WorldCommand.swift`与`PhysicsWorld.swift`两个文件后跑A到E，
  json排序口径md5为`5f3d81379cfd2a76207b7d702f27de96`，与任务给定基线**逐字符相同**；
  `compare_reference.py`68项`failures=0`。见本目录`isolated-swift-reference-run.json`与
  `isolated-compare-reference-report.md`。

## 2. 实现要点（对照文件:行，均为改动后的行号）

1. **`WorldCommand.setDecor`**：`Sources/BalloonCore/WorldCommand.swift:147`（case定义，前接文档注释）。
2. **`PhysicsWorld`分派**：`Sources/BalloonCore/PhysicsWorld.swift:410-412`（`setColor`分支之后）。
3. **右键菜单「图案」子菜单**：`Sources/BalloonSpace/ContextMenuController.swift`
   - 新增闭包`overlayConfig`（25行）/`resolveDecorForSelection`（30行）。
   - `build(for:)`里`menu.addItem(patternMenu(for: b))`紧跟在`colorMenu`之后（168行）。
   - `patternMenu(for:)`方法（218行起）：列出该形状配置的叠加位（勾选=decor含它，点击切换，
     按`config.slots`顺序过滤出"打勾的那些"传`.fixed(ids)`给`resolveDecorForSelection`）、
     「随机换一组」（传配置本身的`selection`）、「无图案」（直接`.none`）。
   - 与`colorMenu`同一层级（顶层条目→一层子菜单→叶子项），不比现有最深子菜单更深
     （Q49：编排者定案「与颜色子菜单同级」）。
4. **菜单栏「图案配置…」**：`Sources/BalloonSpace/AppDelegate.swift`
   - `balloonActionItems()`里新增一行（状态栏左键菜单「气球操作」子菜单内，紧跟在「移除全部气球」
     之后），不放状态栏顶层（决策158明确顶层只留「气球操作」「系统操作」+「设置…」+「退出」四项，
     不应破坏那条约束）。
   - `openPatternSettings()`：打开设置窗口并把`model.selectedTab`设为`.patterns`；不设
     `patternJumpShape`（菜单栏不知道选中哪只气球/哪个类型）。
5. **已有气球「更换图案」解析入口**：`AppDelegate.resolveOverlayDecor(shape:selection:)`——把这一
   类型配置的`selection`换成调用方给的值、`enabled`强制置真（用户对着某一只球的显式操作，不受
   类型级开关影响），再调`OverlayResolver.resolve`（与出生解析共用同一份`overlayRNG`）。
6. **叠加位重排修正**：
   - `Sources/BalloonSpace/OverlayCanvasView.swift`里`OverlaySlotEditor`新增两个纯函数：
     `indexRemap(before:after:)`（按`id`对齐算「旧下标→新下标」搬家表，`Int: Int?`，值为`nil`表示
     这一位已被删除）、`remapDecor(_:using:)`（据此改写一只气球的`decor`，映射不到的连同`tint`
     一起摘掉）。
   - `AppDelegate.fixupOverlayIndices(previous:current:)`：设置变更时对比新旧`shapeOverlays`，
     受影响形状的每只气球算出修正后的`decor`，与当前值不同才发`setDecor`（同一批`enqueue`）；
     从`settingsChanged`里`applyOverlaySettings(previous:)`之后调用。
   - 说明：`AppDelegate`没有可注入的单元测试环境（本仓库现状——没有任何测试直接实例化
     `AppDelegate`），所以这一层glue代码只做人工审读；真正的算法（`indexRemap`/`remapDecor`）
     有单测钉住（见下）。
7. **`balloonctl`/IPC「decor」命令（可选项，已做）**：`Sources/BalloonSpace/IPCCommands.swift`新增
   `case "decor"`（`--slots`/`--tints`逗号数组、`--seed`、或`--none true`清空）；
   `Sources/balloonctl/main.swift`的`parseArguments`把`--slots`/`--tints`纳入逗号列表解析
   （与`--ids`同一口径）、`usage()`补一行；`IPCProtocol.commandNames`加入`"decor"`。
   没有为这条路径单独写IPC层单测——`gas`/`color`等同类命令在本仓库现状里也没有直接跑
   `runIPC`的单测（需要完整`AppDelegate`环境），这与既有约定一致，非本批次引入的空白。

## 3. 测试与套件计数（实测）

全部命令均带 `--disable-sandbox --scratch-path .build-agent-y --jobs 3`。

| 套件 | 执行 | 失败 |
|---|---|---|
| ContextMenuTests | 20（原16+新增4） | 0 |
| PersistenceAndIPCTests | 20（原15+新增5：setDecor编解码往返、setDecor不影响物理、setDecor忽略未知id、indexRemap单测、remapDecor单测） | 0 |
| WorldTests | 13 | 0 |
| LegacyPhysicsWorldTests | 5 | 0 |
| WorldTests+Legacy 合计 | 18 | 0 |
| ContactTests | 4 | 0 |
| （regression抽查）InputRouterTests | 13 | 0 |
| （regression抽查）MaterialTests | 19 | 0 |
| （regression抽查）OverlayEditorTests | 16 | 0 |
| （regression抽查）PatternImageTests | 12 | 0 |
| （regression抽查）SettingsTests | 35 | 0 |

原始stdout见本目录：`persistence-and-ipc-tests.log`、`worldtests-contacttests.log`（含ContactTests+WorldTests）、
`legacy-physics-world-tests.log`、`final-combined-run.log`（ContextMenuTests+PersistenceAndIPCTests+
WorldTests+Legacy+ContactTests合并跑，62项0失败）、`other-suites-regression-check.log`
（InputRouterTests/MaterialTests/OverlayEditorTests/PatternImageTests/SettingsTests，95项0失败，
证明本批改动没有波及批次5留下的图案子系统既有测试）。

**未跑**：`CoveredScreenTests`等长耗时（几百秒级）套件与本批改动的文件（`WorldCommand.swift`只加
一个透传case、`PhysicsWorld.swift`只加3行分派）关联极弱，且A到E参考对照已经证明核心物理逐位不变，
按任务给定的必跑清单（ContextMenuTests/PersistenceAndIPCTests/WorldTests含Legacy/ContactTests）
未要求覆盖，故未跑，节省时间；如需求方要求可另行补跑。

## 4. A到E参考对照流程记录

1. `git archive HEAD | tar -x -C <scratchpad>/pattern-batch-6-snapshot`。
2. 用工作树里改动后的`Sources/BalloonCore/WorldCommand.swift`与`PhysicsWorld.swift`覆盖快照里的
   同名文件（`diff -q`确认仅这两个文件与HEAD不同，其余文件保持`git archive`的干净HEAD版本）。
3. 快照目录内跑
   `python3 scripts/dev/amalgamate.py --harness scripts/dev/harness_main.swift -o data/tests/amalgam.swift`
   → `swiftc -O data/tests/amalgam.swift -o kernel_ref` → `./kernel_ref A B C D E --time`。
4. 归一化：`json.dumps(data, sort_keys=True, separators=(',', ':'))`，剔除`elapsedSeconds`键，
   md5。结果`5f3d81379cfd2a76207b7d702f27de96`，与任务给定基线**逐字符相同**。
5. `python3 scripts/dev/compare_reference.py <isolated_json> data/physics/xpbd-experiment-results.json`：
   `failures=0`，68项全部「通过」。

## 5. 与其他在制品的边界

未触碰`SettingsTabs.swift`/`SettingsView.swift`/`AppSettings.swift`/`SettingsStore.swift`（节能第三批
在另一worktree改）、`LayerManager.swift`、`PowerGovernor.swift`、`WindowTracker.swift`、
`RenderPreview.swift`、`Tests/BalloonCoreTests/RenderMeshTests.swift`（另一位在改，本次`git status`
起点里已显示为`M`，未动）、`Sources/BalloonMeshKit/*`、`docs/`、`PROJECT_STATUS.md`。未`git commit`。
