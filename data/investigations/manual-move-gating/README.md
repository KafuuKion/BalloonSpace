# 「仅移动一次」无窗口时置灰 + 右键弹菜单立刻加选中高亮

需求方 2026-09-18 对决策207 的两条定案。worktree `agent-ac6c53ada7f477b0f`，分支
`worktree-agent-ac6c53ada7f477b0f`，基于 `7b1db04`。全程不开窗口、不截屏、不跑
`scripts/build_app.sh`。构建口径：`swift build/test --disable-sandbox
--scratch-path <worktree>/.build --jobs 6`。

---

## 一、判据抽成纯函数（两处菜单与世界侧同源）

世界侧「仅移动一次」的归还判据是 `RetreatStateMachine.observeManualMoveRelease`
（`Sources/BalloonCore/RetreatStateMachine.swift`），调用点在
`PhysicsWorld.swift:2598`，门限传的是 `PhysicsWorld.crushReleaseMaxOverlap`（0.25）。
判据本体是一句「普通层窗口盖住包围盒外扩安全区的面积比 > 门限」。

改动（核心文件只加一个 `public static func`，另把已有的私有 `overlapRatio` 从实例方法
改成静态，好让两边共用同一份算式；四个调用点加 `Self.` 前缀，**没有改行为**）：

```
public static func canHoldManualMove(windows:boundingBox:maxOverlap:) -> Bool
```

`observeManualMoveRelease` 本身改成调它（`if Self.canHoldManualMove(...) { return false }`
与原来的 `if overlapRatio(...) > maxOverlap { return false }` 逐字等价）。
于是「菜单说可点」与「世界说不归还」**是同一行代码**，不存在两份算式漂移的可能。

应用层 `MenuStructure.canMoveOnce(balloons:windows:maxOverlap:)` 只做两件本地的事：
从快照顶点取包围盒（`MenuStructure.boundingBox(of:)`，与 `SoftBalloon.boundingBox`
同一个定义，差 `Float` 舍入）、多选时合成一个答案（**有一只留得住就可点**，
对应需求方原文「所有选中／全部气球都没有窗口」才置灰）。门限默认取
`PhysicsWorld.crushReleaseMaxOverlap`，菜单不自带门限。

同源由两条测试钉住：

- `testGatingAgreesWithObserveManualMoveReleaseAcrossTheThreshold`：同一份包围盒与窗口表，
  窗口宽度 0 到 0.14 m 逐 5 mm 扫 29 档（跨过门限对应的 34 mm），
  逐档断言「菜单可点 == 世界不归还」。
- `testGatingFollowsTheWorldThreshold`：把 `crushReleaseMaxOverlap` 临时抬到 1.5，
  父项随之置灰——证明菜单用的就是世界那个静态量，不是自己抄了个 0.25。

## 二、置灰：一处与需求方原文冲突，实测后按「能力」那一条落地

需求方原文两句：**(a)** 父项 `isEnabled = false`；**(b)** 二级「保持在前／后方」照常可用。
**在 AppKit 里这两句不可能同时成立**（本轮实测，probe 见下）：

```
parent disabled, enabled-first:  keep.isEnabled -> false
parent disabled, submenu-first:  keep.isEnabled -> false
parent enabled:                  keep.isEnabled -> true
no parent at all:                keep.isEnabled -> true
```

即 `NSMenuItem.isEnabled` 的**读取**会看父项：父项为 false 时，它二级菜单里的项无论构造时
设成什么、设的顺序如何，读回来一律 false；二级菜单本身也打不开（AppKit 不展开禁用项的子菜单）。

按 (a) 的字面落地，代价是没有窗口时**够不到**「保持在前／后方」——而那一项是 IF-6（决策165）
的显式摆放，与身上有没有窗口无关，本来就该一直能用（没有窗口时它恰恰是唯一还有意义的那一项）。
因此落地取 (b)：

- 父项那一行由 `ClickableMenuItemView` 自绘（决策207 第一项就是为此存在的），
  新增 `actionEnabled` 与 `isActionEnabled`：灰字（`disabledControlTextColor`）、
  不高亮、点了不派发。**观感与真置灰一致**（未截图验证，本轨不开窗口）。
- 父项的 `NSMenuItem.isEnabled` 留 true（仅为让二级菜单够得到）。
- 二级「仅移动一次」是原生项，`isEnabled = false`，真置灰——它与父项是同一个动作，
  只灰父项的话用户从这条「原生退路」点下去照样当帧被归还，缺陷没修掉。
- 二级「保持在前／后方」`isEnabled = true`，照常可用。
- 派发口收在 `ClickableMenuItemView.fire()`（父项动作的唯一派发点，AppKit 不会自己派发挂了
  二级菜单的项），灰掉时直接 return，没有「看着灰、点了却有反应」的漏网路径。

**这是本轮唯一一处与需求方字面要求的偏离，需要需求方裁决**：
若坚持 `isEnabled = false`，一行改动即可（`layerMoveItem` 里把 `enabled:` 传成
`enabled && canMoveOnce`），代价是无窗口时整个二级菜单打不开。

## 三、两处菜单的接线

- 右键：`ContextMenuController.windows: () -> [WindowObstacle]` 新闭包，
  `AppDelegate` 注入 `latestObstacles.windows`（与 `snapshot` 同一把 `lock`）。
  `build(for:)` 里对选中集合算一次 `canMoveOnce`（与层级无关，前后两条问的是同一句话）。
- 菜单栏：`AppDelegate.layerMoveAllItem(_:)` 在**同一段临界区**里取快照与窗口表
  （分两次取会读到两个时刻的世界，置灰会与实际差一帧），按全部气球算。

## 四、右键弹菜单时立刻加选中高亮

`InputRouter.mouseDown` 右键命中气球那一支，新增 `selectForContextMenu(id)`：

- 该球**不在**当前选中集合：发 `.selectionChanged(ids: [id])`，选择换成仅它一只（macOS 惯例）。
- 该球**已在**集合里：一条命令都不发，集合原样（多选后右键要能对整个选区动作：
  「你们永远在一起吧」「解除全部连接」）。

时机是**按下那一刻**，不是松开、不是菜单打开时——决策126 的「按下不弹菜单」不变，
但描边要立刻出现。右键拖成框选（决策126）不受影响：`mouseDragged` 转框选后，
框选路径会用框住的集合再发一次，覆盖掉按下那一下的单只选中。左键路径一个字没改。

`ContextMenuController` 那边不用动：它本来就按选中集合发命令（`selectedIDs`）。

## 五、执行数（本 worktree 实测）

| 套件 | 执行 | 失败 |
|---|---|---|
| ContextMenuTests | 33 | 0 |
| MenuStructureTests | 7 | 0 |
| InputRouterTests | 18 | 0 |
| PersistenceAndIPCTests | 27 | 0 |
| SelectionOutlineTests | 5 | 0 |
| ClickThroughLayerTests | 9 | 0 |
| RetreatCoverageTests | 5 | 0 |
| RetreatRestoreTests | 8 | 0 |
| SpawnFitTests | 6 | 0 |
| SqueezeReleaseThresholdTests | 2 | 0 |
| WorldTests | 13 | 0 |
| LegacyPhysicsWorldTests | 5 | 0 |

核心那六个套件一次跑齐 **39 执行 0 失败**（100.6 秒）。

应用层整轨 `--filter BalloonSpaceTests`：**421 执行 1 跳过 1 失败**（360.7 秒）。
唯一那条失败是 `PatternCanvasPreviewTests.testCanvasPreviewFollowsEverySlotParameter`
（`Tests/BalloonSpaceTests/PatternCanvasPreviewTests.swift:149`，
「不透明度 0.35 之后纯红像素应当变少」，实测 7884 对 7884 没变）。

**已 A/B 确认是既有失败，与本轨无关**（实测，不是推测）：把
`git checkout 7b1db04 -- Sources Tests` 退回基线源码后单跑该套件，同一条断言以同样的
7884 对 7884 失败；随后 `git checkout HEAD -- Sources Tests` 加 `git reset` 复原，
工作树与索引都干净。本轨没有碰这条路径上的任何文件
（`PatternImageLibrary`／`OverlayCanvasView`／`SettingsPreview`／`RenderPreview` 一个都没改）。

新增用例 12 条（ContextMenu 7、MenuStructure 2、InputRouter 4，其中
`testRightClickOnRetreatedBalloonDoesNotSendGrabBegin` 是改写而非新增）。

## 六、A 到 E

`scripts/dev/amalgamate.py --harness scripts/dev/harness_main.swift` → `swiftc -O` →
`./kernel A B C D E --time`，去掉 `elapsedSeconds` 后按
`json.dumps(sort_keys=True, separators=(",",":"))` 规范化：

```
md5           5f3d81379cfd2a76207b7d702f27de96
baseline md5  5f3d81379cfd2a76207b7d702f27de96   (data/tests/swift-reference-run-2026-09-17.json)
identical     True
```

**逐位不变**（不是仅 md5 相同，规范化文本字符串本身 `==`）。
`compare_reference.py` 判定：全部通过，67 行对照全绿。

## 七、没做 / 未验证

- 菜单的**观感**一概未验证（不开窗口、不截屏）：父项灰字与真 `isEnabled = false` 的系统画法
  是否一致、置灰后悬停能否展开二级菜单，都只有代码推理。决策207 记的「自绘行与系统画法是否一致」
  这条最大未验证假设**依旧未验证**，本轮还在它上面加了一个「灰态自绘」的分支。
- `PatternCanvasPreviewTests` 那条既有失败**已在本 worktree 追加查修**，见
  `data/investigations/pattern-canvas-opacity-red/README.md`。
- `CoveredScreenTests`（1200 秒量级）未跑；`ContactTests`／`SurfaceForceTests` 未跑。
  理由：核心改动是「私有实例方法改静态 + 加一个纯函数」，没有行为改动，A 到 E 逐位不变，
  退避四条返回判据的套件（RetreatCoverage／RetreatRestore／SqueezeReleaseThreshold／SpawnFit）全过。
  整体全量由主工作树跑。
- 「多选时有一只留得住就可点」是按需求方原文推的（原文说的是「都没有窗口」才置灰），
  但需求方没有正面描述「一半有一半没有」时该怎样，属代理判断。
- 右键在**空白处**按下拖框选、松开时自动弹菜单那条路径（决策135／161）没有改：
  它本来就在松开时按框住的集合发 `selectionChanged`，描边已经有了。

## 八、附：AppKit 连坐的 probe 源码

```swift
import AppKit
func box(parentEnabled: Bool, setOrder: String) -> Bool {
    let sub = NSMenu(); sub.autoenablesItems = false
    let keep = NSMenuItem(title: "keep", action: nil, keyEquivalent: "")
    keep.isEnabled = true
    sub.addItem(keep)
    let parent = NSMenuItem(title: "p", action: nil, keyEquivalent: "")
    if setOrder == "enabledFirst" { parent.isEnabled = parentEnabled; parent.submenu = sub }
    else { parent.submenu = sub; parent.isEnabled = parentEnabled }
    return keep.isEnabled
}
```

`swiftc` 直接编运行，输出见第二节。
