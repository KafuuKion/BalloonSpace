# 四项菜单变更（需求方 2026-09-18 上午提出）

分支 `worktree-agent-aec6f1cba30048d7f`，worktree `.claude/worktrees/agent-aec6f1cba30048d7f`，基于 `d738a09`。

前两位 agent 被会话回滚与额度限制杀掉，交接时 worktree 里留着核心侧的半成品。**接手时实测该半成品
`swift build` EXIT 0**（恢复手册记的「编不过」在本次接手时已不成立，只有测试侧因为
`restoreBalloon` 关联值个数变了而编不过），因此本轮的核心侧工作是核对 + 补齐，不是重写。

## 1. 四项各做了什么

### 第 1 项：新增气球的颜色列表与「父项可点」

- **颜色列表**：`Sources/BalloonSpace/AppDelegate.swift:564`（新增
  `contextMenu.colors = { settingsStore.balloonColors }`）。
  **根因不是决策167 漏了结构，而是这条线从来没接过**：`ContextMenuController.colors` 的默认闭包是
  `{ BalloonColor.presets }`（`Sources/BalloonCore/WorldCommand.swift:198`，硬编码
  `[.ice, .rose, .cream]` 三色），菜单栏用的却是 `settingsStore.balloonColors`。决策167 统一的是两处的
  **结构**（形状 → 颜色 → 花纹），颜色的**来源**分叉一直留着。同一个闭包也供「更换颜色」子菜单用，
  一并跟着补齐。顺带把应用菜单 ⌘N 的「新增气球」同样从硬编码三色改成读设置
  （`AppDelegate.swift:1147`）；那里的形状仍按 `registeredShapes`，没有改成
  `availableShapes()`——那会顺带引入「只出生已启用类型」这条本轮没要的行为变化。
- **父项可点**：`Sources/BalloonSpace/MenuStructure.swift`（新文件）。
  - 机制：AppKit 一旦给 `NSMenuItem` 挂上 `submenu`，它的 `action` 就不再被派发。
    `MenuStructure.clickableParent(_:submenu:enabled:action:)` 给这一行装一个自定义
    `view`（`ClickableMenuItemView`），在 `mouseUp` 里**先 `menu.cancelTracking()` 收菜单、
    再 `target.perform(action)`**（`MenuStructure.swift` 的 `fire()`）。`view` 会把系统画的整行
    连同二级菜单的小三角一起替换掉，所以高亮（`NSColor.selectedContentBackgroundColor` 圆角条，
    内缩 5 pt、圆角 4 pt）、标题（`NSFont.menuFont`、左缩进 21 pt）与小三角都自己画；
    悬停靠 `NSTrackingArea` 记 `hovered` 再 `needsDisplay`（view-based 菜单项的高亮不会自动重绘）。
  - `target`/`action` 仍照常设上：AppKit 不会用它，但自绘视图与单元测试都经由它派发，于是
    「点父项」在测试里与点任何一个普通项写法完全一样。
  - **退路是原生的、而且本来就在**：「新增气球」父项等价于二级第一项「随机气球」，
    「新增气球→某形状」父项等价于该形状二级第一项「随机颜色」，「移动到…」父项等价于
    二级第一项「仅移动一次」。父项可点在实机上若观感不佳，功能一项都不丢。
  - 接入点：右键 `ContextMenuController.swift`（`addBalloonMenu()`、`colorAndPatternMenu(title:shape:)`
    的返回值都改成 `clickableParent`）；菜单栏 `AppDelegate.swift` 的
    `balloonActionItems()` 与 `addBalloonItems()`。
  - 语义：点「新增气球」父项 = 随机类型随机颜色；点某形状 = 该类型随机颜色。两处都**不额外随机图案**，
    走 `resolveOverlayDecor(shape:)`（菜单栏 `AppDelegate.randomColorBalloonCommand(shape:)`，
    右键 `ContextMenuController.performAdd(shape:color:pattern:)` 里的 `resolveDecor`）。
  - 一处**已知的语义差**：右键那边点父项走 `performAdd`，会按「数量」那一行暂存的 `addCount`
    新增（默认 1）；菜单栏那边固定新增 1 只。右键保留 `addCount` 是为了与同一子菜单里
    「随机气球」「某形状→某颜色」一致。

### 第 2 项：右键的「禁用退避」与两级「移动到所有窗口前面／后面」

- **逐球「禁用退避」**：命令 `WorldCommand.setRetreatDisabled(id:disabled:)`
  （`Sources/BalloonCore/WorldCommand.swift`，**IF-9**），世界侧
  `PhysicsWorld.swift:16`（`BalloonInstance.retreatDisabled`）、`:425`（`apply` 分派）、
  `:653`（`recoverCollapsedBalloon` 只复位形状、不换层）、`:735`（出生装不下的观察窗口）、
  `:1872`（`applyCrowdingRetreat` 的拥挤／遮盖／压扁三条）、`:2316`（`endFrame` 的挤压，
  把门限置为无穷，与两个全局开关同一个出口）。快照字段
  `WorldSnapshot.swift`（`BalloonSnapshot.retreatDisabled`，默认 `false`）。
  菜单：`ContextMenuController.swift` 建菜单时读快照的 `retreatDisabled` 作为勾选状态，
  多选时一只一条命令。
  勾上那一刻若正退避中，`apply` 里立刻走 `returnToNormal` 的限速路径回普通层——退避层不与窗口碰撞，
  没有任何力推得动它（决策169 那条老坑）。
- **两级移动**：`WorldCommand.setLayer(ids:layer:sticky:)`，`sticky` 默认 `true`＝IF-6 原有语义。
  - `sticky: true`「保持在前／后方」：`retreat.reset()`，此后没有任何自动逻辑能把它挪回来
    （`CoveredScreenTests.testSetLayerSticksAndIsNotUndoneByRetreat` 钉着）。
  - `sticky: false`「仅移动一次」：`PhysicsWorld.swift:418` 把它登记成一次
    `RetreatStateMachine.forceRetreat(manualOnce: true)`，返回判据
    `observeManualMoveRelease`（`RetreatStateMachine.swift`）与「压扁」「出生在后层」同口径。
    **借用退避状态机而不是「什么都不记」**：后者会让球永久停在那一层——`applyCrowdingRetreat`
    只看普通层的球，四条返回判据又都要求 `isRetreated`，两头都够不着。
  - 菜单结构：`MenuStructure.layerMoveItem(...)`，父项可点＝`sticky: false`，二级
    `[仅移动一次, 保持在前／后方]`。二级那一项仍是勾选项，已经在那一层时再点一次回普通层
    （IF-6 决策165 的语义原样搬深一级）。
  - **「仅移动一次」的一个退化情形，实测确认，需求方要看**：`observeManualMoveRelease`
    看的是包围盒安全区被普通层窗口盖住的面积比（门限 `crushReleaseMaxOverlap = 0.25`），
    所以**气球身上压根没有窗口时，这一次移动在同一帧就被归还**——`apply` 在一帧开头换层，
    同一帧的 `endFrame` 看到重叠比是 0 就把它放回普通层，用户会觉得点了没反应。
    第一版反面用例正是这么红的（覆盖 0.10 的小窗口离气球很远，断言「这一次移动本身要生效」
    直接失败；日志见 `raw/core-coveredscreen.log` 第一次运行）。
    这是「之后退避与返回逻辑照常」这句话本身决定的（没有理由待在那一层就回来），
    不是判据取错；**要不要加一段驻留期是需求方的事**，本轨没有自行加。
    有窗口压着时链条是对的：移过去 → 窗口在就留住 → 窗口撤走才归还（新用例已钉）。

### 第 3 项：菜单栏的「禁用退避」与两级「移动前／后」（全部气球）

- **移动前／后**：`AppDelegate.layerMoveAllItem(_:)` 调同一个 `MenuStructure.layerMoveItem`，
  标题加「全部」，`ids` 取快照里全部气球，放在「气球操作」子菜单的「图案配置…」之后。
- **禁用退避**：`AppDelegate.systemActionItems()` 里的勾选项，`toggleRetreatDisabledAll()`。
  **这是一处代理判断，需求方要看**：需求原文是「（全部气球，与设置里退避总开关镜像勾选）」，
  而设置里并没有单独一个**可写**的「退避总开关」——内核侧的
  `PhysicsSettings.retreatEnabled`（`Sources/BalloonCore/PhysicsSettings.swift:306`）是个
  只读计算属性，等于「允许向窗口后方退避 ‖ 允许向窗口前方退避」，两个开关合起来才是那个总开关
  （`PhysicsWorld.canRetreat` 读的就是它）。因此：
  - 勾选状态 = 两个都关；点一下把两个一起翻过去（取消勾选时两个一起打开，不记住原来哪个是关的——
    只还原一个会让「取消禁用」之后仍有一半不能退，与勾选项的字面意思对不上）。
  - 位置放在「系统操作」而不是「气球操作」：那两个「允许…退避」就在那里，它是同一类东西。
  - **不额外给每只球发逐球 `setRetreatDisabled`**：`WorldCommand` 的文档里写明这是**两个轴**
    （全局开关 vs 逐球开关），混在一起的话取消勾选时无从还原用户逐球勾过的那些。
    这条也是决策158「菜单栏勾选直接镜像设置本身，不做只在菜单里生效的 override」的口径。

### 第 4 项：菜单栏顶层

`AppDelegate.rebuildStatusMenu()`（`AppDelegate.swift:1897` 起）。顶层现在是：
（可选的调试信息）/ 气球操作 / 系统操作 / — / 暂停 / 释放所有资源 / 启动渲染 / — / 设置… / 退出。
**推翻决策158 的「顶层只留两个子菜单加设置加退出」**。「重启渲染」留在「系统操作」——它是出问题时
才用的修复动作，与前三项「现在就要用一下」的性质不同。

- 结构与启用条件在 `MenuStructure.topLevelRuntimeItems(paused:released:...)`，`AppDelegate` 只接动作。
  这样菜单栏结构能在单元测试里核对，不必造一个会起线程、开表面的 `AppDelegate`。
- 「释放所有资源」/「启动渲染」：`AppDelegate.releaseAllResources()` /
  `startRenderingFromRelease()` 只置／清一个 `manualReleaseRequested` 标志再 `reevaluatePower()`，
  **不绕过仲裁自己拆世界**，否则锁屏、电池那些理由会被架空。真正干活的仍是决策200 的
  `teardownWorldForRelease()` / `reconfigureWorldAfterRelease()`。
  仲裁侧新增一条理由 `PowerGovernor.Reason.manualRelease`（`PowerGovernor.swift`），
  档位固定 `.released`，不看「启用时」那个四选一。
- 「启动渲染」**仅已释放时可用**（`released` 为真时才 enabled）；「释放所有资源」在已释放时禁用并勾上，
  让「现在是释放状态」在菜单上看得见。

## 2. 存档

`WorldPersistence.SavedBalloon.retreatDisabled: Bool?`（容缺，与 `decor` 同一条理由：
`Optional` 让合成的 `Codable` 走 `decodeIfPresent`／`encodeIfPresent`，没禁用时连键都不写，
老存档解出 `nil`＝没禁用）。`save` 与 `restoreCommands` 两头都接了。

## 3. 测试（实测）

原始 stdout 在 `raw/`。

应用层的七个套件是最后一次全部改完之后一次跑的（`raw/app-final.log`，合计 147 项 0 失败）；
核心的五个快套件见 `raw/core-fast.log`。

| 套件 | 执行 | 失败 | 秒 | 备注 |
|---|---|---|---|---|
| ContextMenuTests | 26 | 0 | 0.50 | 原 20，新增 6 |
| MenuStructureTests（新） | 5 | 0 | 0.003 | 菜单栏共用结构 |
| PersistenceAndIPCTests | 25 | 0 | 16.9 | 原 21，新增 4 |
| CustomGasTests | 11 | 0 | 0.53 | 只改了模式的关联值个数 |
| PowerGovernorTests | 32 | 0 | 0.008 | 新增 `Reason` 一条后仍全绿 |
| PowerRuntimeControllerTests | 7 | 0 | 0.002 | |
| SettingsTests | 41 | 0 | 0.054 | |
| RetreatCoverageTests | 5 | 0 | 49.2 | 不变 |
| WorldTests | 13 | 0 | 43.0 | 不变 |
| LegacyPhysicsWorldTests | 5 | 0 | 0.006 | 不变（含 Legacy 合计 18） |
| SpawnFitTests | 6 | 0 | 13.5 | 不变 |
| SqueezeReleaseThresholdTests | 2 | 0 | 19.5 | 不变 |
| CoveredScreenTests | 12 | 0 | 见下 | 原 9，新增 3 |

**`CoveredScreenTests` 的 12 项没有在同一个进程里一次跑完，要写清楚**（这台机器整轮都在跑
另外四五个 agent 的测试，负载一度到 55）：

1. `raw/core-coveredscreen-run1-summary.txt`：一次跑完 12 项，2503.9 秒，**1 失败**——失败的是
   反面用例的第一版（见上面「第 2 项…退化情形」）。其余 11 项全过。
   （该文件是**转录**：第一次运行的原始 stdout 被第二次整套运行重定向到同一文件名时覆盖了，
   属操作失误，文件里写明了。）
2. 改完那一条之后 `raw/core-coveredscreen-rerun.log`：4 项 `setLayer` 相关用例（含改后的反面用例）
   **4 执行 0 失败**，9.7 秒。
3. `raw/core-coveredscreen-run2-partial.log`：再整套跑一遍，前 7 项全过，跑到第 8 项
   `testRetreatDisabledKeepsBalloonsInTheNormalLayer` 时**进程直接退出**（EXIT 1，日志无崩溃堆栈，
   只有 swift-testing runner 打出「0 tests in 0 suites passed」）。与
   `data/investigations/notes-spawn-two-stage/merge-into-main.md` 记过的那次插曲**同一症状**，
   判定同样是并发负载下的假阳性——
4. `raw/core-coveredscreen-run2-rest.log`：负载降下来后单独重跑剩下的 2 项，**2 执行 0 失败**
   （`testRetreatDisabledKeepsBalloonsInTheNormalLayer` 203.1 秒，该用例在第 1 次整套跑里也过了，
   367.98 秒）。

**合起来 12 项全部有绿色记录，但「一个进程里 12/0」这个数字本轮没拿到。**

新增用例：

- `ContextMenuTests`：两级移动的两种命令、二级勾选与回普通层、禁用退避勾选反映快照、
  多选与无气球时的启用、两个父项可点（走自绘视图的 `fire()`）、形状父项的 `resolveDecor`、
  两处颜色列表跟着注入的颜色表走。
- `MenuStructureTests`（新建，同文件内）：顶层三项的标题与启用条件、三项各接各的动作、
  菜单栏两级结构与右键共用、二级勾选回普通层、禁用时自绘视图点击不生效。
- `PersistenceAndIPCTests`：`setRetreatDisabled` 往返、`setLayer` 的 `sticky` 往返与默认 `true`、
  存档往返、老存档缺键容缺。
- `CoveredScreenTests`：A/B 对照的「禁用退避的球在 96% 覆盖下一只不退」、
  「勾上那一刻正退避的球当帧回普通层」、以及需求要的反面用例
  `testNonStickyLayerMoveIsHandedBackWhenTheWindowLeaves`（非 sticky 移动会被归还；
  同一场景里再跑一遍 `sticky: true` 作对照，它不该被归还）。
  这一条**第一版写错了两次，两次都是实测纠正的**，记下来免得以后再踩：
  1. 场景取覆盖 0.10（窗口离气球很远）→ 重叠比是 0，移过去当帧就被归还，
     「这一次移动本身要生效」直接红。改成「构造一个正压在气球包围盒上的窗口」。
  2. 窗口压上了但仍然红：后方层不与窗口碰撞，开着重力的球在那 60 帧（1 秒）里掉出了窗口范围，
     重叠比自己降到门限以下。改成 `gravity = 0` 加关漏气，让「归还」只能由撤窗口触发。
  两条都写进了用例的注释里。

## 4. 参考对照 A 到 E（隔离快照，实测）

流程与 `data/investigations/notes-spawn-two-stage/merge-into-main.md` §4 相同：
`git archive HEAD` 展开到 scratchpad，把 `Sources/BalloonCore/{PhysicsWorld,RetreatStateMachine,
WorldSnapshot,WorldCommand}.swift` 覆盖为工作树版本，`amalgamate.py --harness harness_main.swift`
→ `swiftc -O` → `./kernel_ref A B C D E --time`。

- 规范化（`json.dumps(sort_keys=True, separators=(',',':'))`、去掉 `elapsedSeconds`）md5：
  **`5f3d81379cfd2a76207b7d702f27de96`**。
- 同一规范化对仓库基线 `data/tests/swift-reference-run-2026-09-17.json`：
  **`5f3d81379cfd2a76207b7d702f27de96`**，逐位相同。
- `compare_reference.py`：`failures=0`，68 项全过。

## 5. 没做的与要需求方看的

- **观感全部没有验证**：本轨不开窗口、不截屏。父项可点那一行是自绘的，高亮色、缩进、
  小三角的尺寸与系统画法**是按已知的原生做法推的，不是比对出来的**；
  「带 submenu 的项挂了自定义 view 之后，悬停还能不能正常展开二级菜单」同样只是推测，
  未在真实菜单上验证。功能上有原生退路（见 §1 第 1 项）。
- 菜单栏「禁用退避」的镜像口径是代理判断（§1 第 3 项），需求方确认。
- 右键点「新增气球」父项会按「数量」那一行的暂存值新增（默认 1），菜单栏固定 1 只。
- `docs/` 与 `PROJECT_STATUS.md` 本轨不改；IF-9 的登记文字随回报交给编排者。
- 没有给 `setRetreatDisabled` 加 `balloonctl` 的 IPC 子命令：主工作树另一条轨正在同一个
  `IPCCommands.swift` 里加 `balloonctl retreat`，本轨避开这个文件以免制造合并冲突。
