# wip/retreat-and-notes-2026-09-17 合并验证（2026-09-17）

验证对象：分支 `wip/retreat-and-notes-2026-09-17`，提交 `efc1216`（标签 `handoff-2026-09-17`），与 `main`
的分叉点 `git merge-base main efc1216` = `5623c52`。本文档写作时 `main` 的 HEAD 是 `d7d83e7`。

验证方法：全程只读工作树。用 `git archive efc1216 | tar -x` 在 scratchpad 建独立快照，在快照自己的
`--scratch-path` 下跑 `swift test --disable-sandbox --jobs 3`，不触碰仓库工作树，不 checkout、不 commit。

---

## 状态：验证已完成

全量测试（efc1216 快照，260项，耗时约37.6分钟）与 main 对照测试（`AssetRuntimeTests` 套件）均已跑完。
结论见第6节。

---

## 1. 分支改动范围（`git diff 5623c52 efc1216 --stat`）

```
 Sources/BalloonCore/ContactSolver.swift       |  91 +++-
 Sources/BalloonCore/PhysicsWorld.swift        |  56 ++-
 Sources/BalloonCore/RetreatStateMachine.swift |  84 ++--
 scripts/dev/band_main.swift                   | 461 +++++++++++++++++++
 scripts/dev/neck_main.swift                   | 619 ++++++++++++++++++++++++++
 scripts/dev/notes_spawn_main.swift            | 513 +++++++++++++++++++++
 6 files changed, 1773 insertions(+), 51 deletions(-)
```

产品代码只涉及三个文件；`scripts/dev/` 下三个文件是全新的离屏探针，不影响任何产品路径（未被
`Package.swift` 任何 library/executable target 以外的方式引用，也不改变已有文件）。

**文件级冲突风险：无。** `main` 自分叉点 `5623c52` 以来的自身提交（`f941c9f`→`d7d83e7`）只改了
`PROJECT_STATUS.md`、`Sources/BalloonSpace/AppDelegate.swift`、`docs/development-guide.md`、
`packaging/Info.plist`（`git diff 5623c52 d7d83e7 --stat` 核实），与本分支改动的三个产品文件完全不
重叠。也就是说 `c633fcf`（"决策181、182 定案"）只是把决策写进了文档，`InputRouter.swift`（决策182）
与"单帧位移上限"（决策181）都**尚未在任何提交里实现**——本分支不含这两处，合并与否都不影响它们
待办。

## 2. 逐条行为改动清单（只读审查，通读 diff 得出，未改任何代码）

### ContactSolver.swift

1. 新增 8 个 `diagnostic*` static（`diagnosticSelfCollision`/`diagnosticMargin`/`diagnosticMaxCorrection`
   三个 `Optional` 覆盖量、`diagnosticCounters` 开关、以及 `diagnosticSelfCandidates`/
   `diagnosticUntangleHits`/`diagnosticRingBlocked`/`diagnosticSelfPenetrating` 四个计数器）。全部默认
   `nil`/`false`/`0`。配套的 `selfCollisionEffective`/`marginEffective`/`maxCorrectionEffective` 计算属性
   在覆盖量为 `nil` 时退化为原始存储属性，产品路径逐位不变——**已用 grep 核实**：这些 static 只在
   `ContactSolver.swift` 自身和 `scripts/dev/press_main.swift`（探针）里被引用，`PhysicsWorld.swift`
   与 `RetreatStateMachine.swift` 都不引用。
2. **真实行为改动（notes 解缠守恒化，核心修复）**：自碰撞“解缠”（untangle）修正从只推 `c.vertex`
   一个顶点的单边位移，改成对穿透顶点与目标边两端点做**质量加权三点分配**
   （`m_v·dP + m_e0·dA + m_e1·dB = 0`），使其同时守恒线动量与角动量。这是文档定位的"notes 自转"真因
   的修复。
3. **配套的钳制语义改变**：`maxCorrection` 原来直接夹在解缠位移向量的长度上；现在改成先算一个
   "目标相对位移量"（`(cross.depth + r) * untangleRelaxation`），夹在这个标量上，再按质量权重分配到
   三个顶点。这是一个新的钳制口径，只作用于解缠分支（`isSelf && selfCollisionUntangle` 且环距过
   `untangleMinRing` 门限时才触发，即 notes 那种自碰撞场景）。
4. 非解缠的普通接触路径把 `margin`/`maxCorrection` 直接引用换成 `marginEffective`/
   `maxCorrectionEffective`——诊断量为 nil 时逐位不变。
5. **未发现**遗留调试打印、TODO、被注释掉的代码；diff 里新增行没有 `print(`/`TODO`/`FIXME`（已用 grep
   核实，且已排除 `PhysicsWorld.swift:1717` 那处 `print` ——它是分叉点之前就存在的旧代码，不属于本次
   diff）。默认值本身没有改变（`margin`、`maxCorrection`、`untangleMinRing` 等常量原值不变，只是新增了
   一条可选覆盖通道）。

### PhysicsWorld.swift

1. **新行为（右键/抓取前移只生效一次，不锁死）**：新增私有字典
   `layerBeforeGrabPromotion: [BalloonID: BalloonLayer]`。`.grabBegin` 把处于退避层的球提到 `.front`
   前会先记下原层级；`.grabEnd`、`.surfaceForceEnd`（新增了归还调用）会调用新增的
   `restoreGrabPromotedLayer` 把层级还回去，条件是「层级仍是 `.front` 且退避仍成立」；`.pin`/`.unpin`/
   显式 `setLayer`/`returnToNormal` 则清掉这条记录而不归还（显式选择优先）。销毁气球时按存活集合过滤
   该字典，防止编号复用导致的错误归还。这是 PROJECT_STATUS 第七节表格第一行「右键 `grabBegin`
   把已退避的球永久提到 `front`」的修复（三条单向阀之一），**不是**决策182。已核实：决策182 决定的路线
   （甲：右键不再发 `grabBegin`，改 `InputRouter.swift`）**在本分支和 main 里都还没有实现**——
   `git diff 5623c52 efc1216 --name-only` 不含 `InputRouter.swift`/`ContextMenuController.swift`，
   当前 main HEAD 的 `InputRouter.swift:168` 仍在右键路径发送 `.grabBegin`。也就是说
   `d7d83e7` 的提交 `c633fcf`（"决策181、182 定案"）只是把决策**写进了文档**，代码尚未跟进；
   本分支的这处改动是给"决策182 定案之前就已确认的旧缺陷"打的补丁，二者不冲突但也不是同一件事。
2. **核心修复**：`observeRetreated` 调用点新增第三个实参
   `maxOverlap: PhysicsWorld.crushReleaseMaxOverlap`（0.25），把“挤压”退避的返回判据从
   “致压窗口是否还与包围盒+18mm 安全区相交”改成与“压扁”同口径的“重叠比例是否降到阈值以下”。
   这是三条单向阀里“最大化窗口下挤压退避永不返回”的修复。
3. `debugRetreatReason` 新增独立的“压扁”分类（原来与“挤压”共用一个返回值），纯诊断字符串，无物理
   影响。
4. 新增 `b.retreat.tickRetreated(frameDt)` 调用，喂给 `RetreatStateMachine` 新增的 `retreatedDuration`
   计时器——按注释和代码核实，**这个计时器目前只是诊断量，不参与任何返回判据**（判据仍然全部基于
   窗口重叠几何）。
5. 其余为注释更新，无行为变化。
6. **未发现**遗留调试打印/TODO/被注释掉的代码/默认值改变（`crushReleaseMaxOverlap` 数值本身
   没变，只是新增了一处复用）。

### RetreatStateMachine.swift

1. 新增 `retreatedDuration` 字段与 `tickRetreated` 方法——诊断用，已核实不参与判据。
2. **核心修复**：`observeRetreated` 签名新增 `maxOverlap: Double = 0`，内部逻辑从"任一致压窗口与扩边
   AABB 相交即视为仍被挡"改成计算窗口对扩边 AABB 的**重叠面积比**，与 `observeCrushRelease`/
   `observeCoverageRelease` 同一算法风格。**已排查默认值 `= 0` 的风险**：全仓唯一的生产调用点在
   `PhysicsWorld.swift`，显式传了 `0.25`；另有一份 `data/tests/amalgam.swift` 里的旧签名调用，但那个
   文件不在 `Package.swift` 任何 target 里、是分叉点之前（`774c25a`）就存在的历史快照文件，本次分支
   未触碰它，不参与编译也不参与 `swift test`。`Tests/` 目录下没有任何直接调用
   `observeRetreated`/构造 `RetreatStateMachine` 的测试。故这个默认参数不构成隐藏风险。
3. 新增私有方法 `finishRetreat()`，把四条返回判据（`observeRetreated`/`observeCrowdRelease`/
   `observeCrushRelease`/`observeCoverageRelease`）原来重复的收尾代码（清 `isRetreated`/`isCrowded`/
   `isCovered`/`isCrushed`/`blockerIDs`）合并成一处，并统一清 `retreatedDuration`。逐行核对：合并前后
   每条路径清的字段集合相同，是纯重构，不改变行为。
4. 其余为注释更新（记录被否掉的定时重试方案等），无行为变化。
5. **未发现**遗留调试打印/TODO/被注释掉的代码。唯一的“默认值”是上面第2点的 `maxOverlap: Double = 0`，
   已核实不影响任何现有调用方。

## 3. 依赖判定（“退避半”与“notes 半”能否分别合并）

**结论：两半互相独立，无代码依赖，理论上可以分别合并。**

- `PhysicsWorld.swift` 只把 `ContactSolver` 作为私有成员实例化（`private var contactSolver =
  ContactSolver()`，这一行在分叉点之前就存在，不属于本次 diff），未引用本次新增的任何
  `ContactSolver.diagnostic*` static 或 `untangleTarget` 相关改动。
- `RetreatStateMachine.swift` 完全不引用 `ContactSolver`（grep 结果为空）。
- `ContactSolver.swift` 的新增 static 只被自己和 `scripts/dev/press_main.swift`（探针，不影响产品
  path）引用。
- 三个产品文件的改动在语义上也各自独立：退避半解决“窗口压不动气球”（右键永久前移、挤压返回判据
  失效、压扁定时重试失效注释）；notes 半解决“解缠单边推导致自转”。二者分别有独立的离屏复现工具
  （`band_main.swift`/`notes_spawn_main.swift`）和独立的 A/B 证据链。

因此若要拆分，可以只取 `PhysicsWorld.swift` + `RetreatStateMachine.swift` 的 diff 合并（退避半），
或只取 `ContactSolver.swift` 的 diff 合并（notes 半），两者互不需要对方即可独立编译和工作。

---

## 4. 全量测试结果（efc1216 快照，`swift test --disable-sandbox --jobs 3`，单进程串行、未加 `--parallel`）

**总计：260 项，12 处失败（0 unexpected），耗时 2255.179 秒（约37.6分钟）。退出码需以日志内容为准
——本机 `swift test 2>&1 | tee log` 之后取的 `$?` 实际是 `tee` 的退出码（管道陷阱，PROJECT_STATUS
里提醒过的同一类坑），不能拿来判断 swift test 本身是否成功；已改为直接数日志里的
`Executed N tests, with F failures` 与 `Test Case '...' failed (...)` 行数，两者互相印证：
全日志里恰好 2 条 `Test Case ... failed`，与套件级 `1+11=12` 处失败断言（同一测试内多条 `XCTAssert`
计为多条 failure）完全对得上。**

**失败的测试用例只有两个（不是文档预期的一个）：**

| 测试用例 | 状态 | 说明 |
|---|---|---|
| `DragBrakeOrientationTests.testRigidRotationMustNotChangeTheDeformationRisk` | **预期红**（决策180 验收件，故意留红） | 11条断言失败，覆盖 round/heart/treble/notes/donut/bunny/rabbit-cookie 七个形状，与历史记录（730b508 全量实测）的性质一致 |
| `AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous` | **非预期，需要对照** | `AssetRuntimeTests.swift:123: XCTAssertLessThan failed: ("0.46080994606018066") is not less than ("0.35") - treble 重新打结后充到标准 腔形态参数跳变` |

**即：预期红不是唯一失败。** 触发任务里第4步的对照条件（失败落在点名的 `AssetRuntimeTests`），已在
main 做对照，见下面第5节。

### 逐套件结果（点名的七个 + 相关）

| 套件 | 项数 | 结果 | 耗时 |
|---|---|---|---|
| `CoveredScreenTests` | 9 | **全绿** | 1238.520 s |
| ├─ `testCrushedBalloonComesBackWithoutTeleporting` | | 绿 | 174.616 s |
| ├─ `testCrushedRetreatDoesNotOscillate` | | 绿 | 216.636 s |
| ├─ `testExtremeCoverageStillRetreats` | | 绿 | 254.525 s |
| ├─ `testOrdinaryWindowCoverageSquashesButDoesNotRetreat` | | 绿 | 589.086 s |
| ├─ `testSetLayerSticksAndIsNotUndoneByRetreat` | | 绿 | 3.088 s |
| ├─ 其余4项（`testLowCoverageSpawnIsUnchanged`/`testSetLayerAppliesToEveryGivenBalloon`/`testSetLayerRoundTripsThroughCodable`/`testSpawnFallsBackToTheLeastOverlappingSpot`） | | 绿 | 均<1s |
| `AssetRuntimeTests` | 2 | **1项红**（见上表） | 228.847 s |
| `CollapseResistanceTests`（类，文件同名） | 4 | 全绿 | 67.231 s |
| `MembraneDegradationTests`（同一份文件里的第二个类，含文档点名的 `testLowestQualityTierStaysBounded`） | 1 | 绿 | 121.705 s |
| `RetreatTests.swift`（实际类名是 `RetreatCoverageTests`，与文档口径的文件名不同，逐项核对过是同一份） | 5 | 全绿 | 24.992 s |
| `ContactTests` | 4 | 全绿 | 0.347 s |
| `SurfaceForceTests` | 13 | 全绿 | 66.880 s |
| `DragBrakeOrientationTests` | 2 | **1项预期红** | 0.164 s |

（`CollapseResistanceTests.swift` 这个文件里实际定义了两个 XCTestCase 类——`CollapseResistanceTests`
4项和 `MembraneDegradationTests` 1项，日志按类名分别报告，两个套件合计5项全绿，与文件里 `grep func
test` 数出的5个一致，只是类名切分和文件名不完全对应，行为审查无影响。）

## 5. main（d7d83e7）对照结果——针对 `AssetRuntimeTests` 的非预期失败

**结论：这是分支引入的真实回归，不是 main 上既有的问题。**

在 main（`d7d83e7`）的独立快照、独立 `.build` 上用 `--filter AssetRuntimeTests` 只跑这一个套件：

| | efc1216（本分支） | main（d7d83e7） |
|---|---|---|
| `AssetRuntimeTests` 套件 | **1项失败**（2项中） | **全绿**（2项） |
| `testInflateDeflateSnapshotsAreContinuous` | **失败**，181.923 s | 通过，127.964 s |
| `testStretchedThroatsGrowPastStandardAtMaxInflation` | 通过，46.924 s | 通过，21.985 s |
| 套件总耗时 | 228.847 s | 149.949 s |

**读代码确认失败的确切含义**（`Tests/BalloonMeshKitTests/AssetRuntimeTests.swift:87-124`）：失败断言是
第123行 `XCTAssertLessThan(worstChamberShape, 0.35, ...)`——`worstChamberShape` 只统计**腔区域**
（`ri < chamberCount`，不含气嘴区）逐帧形态参数变化的最大值，是这条测试专门用来避开"气嘴区 s_key 病态
会正常跳变"（注释里明确排除的已知抖动）之后剩下的、专盯腔体的判据。失败信息
`"0.46080994606018066" is not less than ("0.35") - treble 重新打结后充到标准 腔形态参数跳变`
**明确点名**：`treble` 形状在"放空后重新打结、再充到标准形态"这一阶段，腔体形态参数发生了
0.461 的跳变，超过0.35的门限；这是**腔体**，不是文档已知会抖动的气嘴区。

**归因到位**：`BalloonMeshKit` 的 `Package.swift` 依赖 `BalloonCore`；这个测试驱动的是
`PhysicsWorld.step`+`inflate`+`tieNozzle`，"重新打结"这个阶段名字直译就是"先解开、再系上"——
`treble`（谱号形状）与 `notes`、`donut`、`bunny` 一样是几何上会自我靠近/自缠绕的形状，"重新打结"这一步
必然要走自碰撞解缠（`ContactSolver.selfCollisionUntangle`）那条代码路径。这正是本分支在 `ContactSolver`
里改动的核心——把单边解缠位移换成质量加权三点分配。main 上同一测试全绿，快照/测试代码/其余产品代码
都相同，唯一变量是 `ContactSolver.swift` 的这处改动，**故障可以归因到 notes 那一半的解缠改动**。

这也印证了 PROJECT_STATUS 交接段自己的判断——"notes 那一半仍然没有任何 swift test 覆盖……落之前要跑
`AssetRuntimeTests`"，如今补跑之后，确实抓到了一个此前未被发现的真实回归，只是表现形式（`treble`
的腔体形态跳变）与文档当时点名的"未确认的代价"（`notes` 形状的 band:0.82 尾部纠缠度）不是同一件事，
是又一个独立的问题。

**未做的进一步归因**：本次验证止步于"确认是分支引入、且是解缠路径"，未进一步定位是质量加权分配本身
的问题、还是新的 `maxCorrection` 钳制口径（夹在"目标相对位移"而非"顶点位移向量"上）改变了收敛行为、
或是两者叠加。接手可以在这一路径上加诊断输出（`ContactSolver.diagnosticCounters` 现成可用）对比
改前改后 treble 重新打结那一段的解缠命中次数与逐帧位移，定位是分配公式的符号/权重写反，还是钳制值
本身偏大导致多次迭代累积误差。

## 6. 合并结论

**一句话结论：不能整体合并；退避半（`PhysicsWorld.swift` + `RetreatStateMachine.swift`）可以合，
notes 半（`ContactSolver.swift`）不能在当前状态下合——它让 `AssetRuntimeTests` 里一项已确认在
main 上全绿的用例回归，且已用 main 快照对照排除了"main 上本来就红"的可能。**

- **退避半**：`CoveredScreenTests`（9/9，含点名的5项验收关键用例）、`ContactTests`（4/4）、
  `SurfaceForceTests`（13/13）、`RetreatCoverageTests`（即文档口径的"RetreatTests"，5/5）全绿；
  与 `ContactSolver.swift` 无代码依赖（第3节已核实）；可以独立合并到 main。
- **notes 半**：`ContactSolver.swift` 的解缠质量加权改动本身修复了一个真实、已用数字证明的自转缺陷
  （详见分支自身文档记录的 A/B），但**它引入了一个新的、此前完全没被任何 `swift test` 覆盖过的回归**
  （`AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous` 里 treble 形状"重新打结后充到标准"
  阶段的腔体形态参数跳变超限），在合并前必须先修好这条回归、并把 `AssetRuntimeTests` 跑绿，或者
  至少对这条新失败给出经过验证的解释（例如证明0.35的门限本身需要为质量加权分配后的新收敛曲线上调，
  而不是真的形状变差了）。**不建议在没有这一步的情况下合并 notes 半。**
- **两半互相独立**（第3节已用 grep 核实无引用关系），可以只合并退避半、把 notes 半留在分支上继续修。

## 7. 尚未做完 / 后续可接手的事项

1. 上面第5节"未做的进一步归因"：定位 `AssetRuntimeTests` 回归的具体代码原因（分配公式 vs 钳制口径）。
2. 本次验证按任务要求只用 `--filter AssetRuntimeTests` 对照了这一个套件（唯一出现非预期失败的套件）；
   `CollapseResistanceTests`/`MembraneDegradationTests` 在 efc1216 上本身就是全绿，未触发对照条件，
   未额外对照 main（没有必要，双方都是绿）。
3. 未做 `data/tests/` 里的历史 `amalgam.swift` 清理——它是分叉点前（`774c25a`）就有的过期快照文件，
   不在任何 target 里、不参与编译，本次审查确认与合并决策无关，但如果以后有人靠它编译探针会得到过期
   代码，值得单独清理或标注（不在本次任务范围内，未动）。
4. 未验证 `scripts/dev/` 三个新增探针文件本身的正确性（离屏复现工具），只确认它们不影响产品编译与
   产品行为；如需要复用这些工具做后续回归定位（上面第1项），要先确认它们能在当前快照下正常跑。

## 附录：原始日志摘要与完整失败列表

原始日志文件现在还在 scratchpad（进程临时目录，**不保证长期保留**，仅供当次会话内追溯）：
- `efc1216` 全量：`.../scratchpad/wip-efc1216/full-test.log`（1147行）
- `main d7d83e7` 对照：`.../scratchpad/main-d7d83e7/assetruntime-test.log`

以下是两条失败用例的完整原始输出（已核对，是日志里的全部失败行，无删减）：

### 1. `AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous`（非预期，efc1216 独有）

```
Tests/BalloonMeshKitTests/AssetRuntimeTests.swift:123: error: -[BalloonMeshKitTests.AssetRuntimeTests testInflateDeflateSnapshotsAreContinuous] : XCTAssertLessThan failed: ("0.46080994606018066") is not less than ("0.35") - treble 重新打结后充到标准 腔形态参数跳变
Test Case '-[BalloonMeshKitTests.AssetRuntimeTests testInflateDeflateSnapshotsAreContinuous]' failed (181.923 seconds).
```

### 2. `DragBrakeOrientationTests.testRigidRotationMustNotChangeTheDeformationRisk`（预期红，决策180 验收件）

```
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("1.0") is not equal to ("0.0") +/- ("0.02") - round：刚体旋转90度把濒危度从0.0改成了1.0，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:58: error: ... XCTAssertGreaterThan failed: ("0.0") is not greater than ("0.5") - round：转90度之后拖拽刹车只剩0.0，抓取合力被乘掉了，用户会感到拖不动
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("0.3671376577005303") is not equal to ("0.0") +/- ("0.02") - heart：刚体旋转90度把濒危度从0.0改成了0.3671376577005303，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("1.0") is not equal to ("0.0") +/- ("0.02") - treble：刚体旋转90度把濒危度从0.0改成了1.0，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:58: error: ... XCTAssertGreaterThan failed: ("0.0") is not greater than ("0.5") - treble：转90度之后拖拽刹车只剩0.0，抓取合力被乘掉了，用户会感到拖不动
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("0.8066111818851296") is not equal to ("0.0") +/- ("0.02") - notes：刚体旋转90度把濒危度从0.0改成了0.8066111818851296，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("0.09413806332204733") is not equal to ("0.0") +/- ("0.02") - donut：刚体旋转90度把濒危度从0.0改成了0.09413806332204733，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("1.0") is not equal to ("0.0") +/- ("0.02") - bunny：刚体旋转90度把濒危度从0.0改成了1.0，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:58: error: ... XCTAssertGreaterThan failed: ("0.0") is not greater than ("0.5") - bunny：转90度之后拖拽刹车只剩0.0，抓取合力被乘掉了，用户会感到拖不动
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:56: error: ... XCTAssertEqualWithAccuracy failed: ("0.8859616141181947") is not equal to ("0.0") +/- ("0.02") - rabbit-cookie：刚体旋转90度把濒危度从0.0改成了0.8859616141181947，形变判据不是旋转不变的
Tests/BalloonCoreTests/DragBrakeOrientationTests.swift:58: error: ... XCTAssertGreaterThan failed: ("0.38012795293935076") is not greater than ("0.5") - rabbit-cookie：转90度之后拖拽刹车只剩0.38012795293935076，抓取合力被乘掉了，用户会感到拖不动
Test Case '-[BalloonCoreTests.DragBrakeOrientationTests testRigidRotationMustNotChangeTheDeformationRisk]' failed (0.103 seconds).
```

（以上11条断言全部来自同一个测试用例的循环体，按形状逐条记录，符合决策180 文档描述的"round与treble从
0.000跳到1.000"等已知性质；只有 round/heart/treble/notes/donut/bunny/rabbit-cookie 七个形状触发，
其余形状不在这条测试的形状列表内或未越界。）

### 全量 260 项逐套件耗时与结果，完整机器可读摘要（从日志提取，未删减）

```
Executed 2 tests, with 1 failure (0 unexpected) in 228.847 (228.848) seconds   -- AssetRuntimeTests
Executed 10 tests, with 0 failures (0 unexpected) in 32.178 (32.180) seconds   -- AttachmentTests
Executed 4 tests, with 0 failures (0 unexpected) in 67.231 (67.233) seconds    -- CollapseResistanceTests
Executed 4 tests, with 0 failures (0 unexpected) in 0.002 (0.003) seconds      -- ConnectionBandTests
Executed 4 tests, with 0 failures (0 unexpected) in 0.347 (0.347) seconds      -- ContactTests
Executed 12 tests, with 0 failures (0 unexpected) in 0.365 (0.366) seconds     -- ContextMenuTests
Executed 9 tests, with 0 failures (0 unexpected) in 1238.520 (1238.524) seconds -- CoveredScreenTests
Executed 4 tests, with 0 failures (0 unexpected) in 0.277 (0.278) seconds      -- DisplayRebuildTests
Executed 2 tests, with 11 failures (0 unexpected) in 0.164 (0.164) seconds     -- DragBrakeOrientationTests
Executed 11 tests, with 0 failures (0 unexpected) in 2.300 (2.300) seconds     -- GasNetworkTests
Executed 3 tests, with 0 failures (0 unexpected) in 52.380 (52.380) seconds    -- GrabAnchorTests
Executed 4 tests, with 0 failures (0 unexpected) in 5.212 (5.212) seconds      -- HitTestTests
Executed 3 tests, with 0 failures (0 unexpected) in 0.002 (0.002) seconds      -- HydrostaticsTests
Executed 3 tests, with 0 failures (0 unexpected) in 134.589 (134.589) seconds  -- ImplicitSolverTests
Executed 12 tests, with 0 failures (0 unexpected) in 0.003 (0.004) seconds     -- InputRouterTests
Executed 4 tests, with 0 failures (0 unexpected) in 0.000 (0.001) seconds      -- LatexPropertiesTests
Executed 5 tests, with 0 failures (0 unexpected) in 0.001 (0.001) seconds      -- LegacyPhysicsWorldTests
Executed 7 tests, with 0 failures (0 unexpected) in 0.004 (0.005) seconds      -- LightingTests
Executed 19 tests, with 0 failures (0 unexpected) in 0.002 (0.003) seconds     -- MaterialTests
Executed 1 test, with 0 failures (0 unexpected) in 121.705 (121.706) seconds   -- MembraneDegradationTests
Executed 6 tests, with 0 failures (0 unexpected) in 6.790 (6.791) seconds      -- MeshKitTests
Executed 13 tests, with 0 failures (0 unexpected) in 201.874 (201.876) seconds -- MultiDisplayTests
Executed 10 tests, with 0 failures (0 unexpected) in 0.419 (0.420) seconds     -- OverlayPlacementTests
Executed 12 tests, with 0 failures (0 unexpected) in 0.017 (0.018) seconds     -- PatternImageTests
Executed 2 tests, with 0 failures (0 unexpected) in 27.742 (27.742) seconds    -- PatternUVStabilityTests
Executed 10 tests, with 0 failures (0 unexpected) in 4.138 (4.139) seconds     -- PersistenceAndIPCTests
Executed 7 tests, with 0 failures (0 unexpected) in 8.520 (8.521) seconds      -- ReferenceExperimentTests
Executed 3 tests, with 0 failures (0 unexpected) in 0.108 (0.108) seconds      -- RenderMeshTests
Executed 5 tests, with 0 failures (0 unexpected) in 0.007 (0.007) seconds      -- RenderSurfaceTests
Executed 5 tests, with 0 failures (0 unexpected) in 24.992 (24.993) seconds    -- RetreatCoverageTests
Executed 5 tests, with 0 failures (0 unexpected) in 0.002 (0.003) seconds      -- SelectionOutlineTests
Executed 29 tests, with 0 failures (0 unexpected) in 0.045 (0.047) seconds     -- SettingsTests
Executed 2 tests, with 0 failures (0 unexpected) in 0.001 (0.001) seconds      -- ShapeBuilderTests
Executed 13 tests, with 0 failures (0 unexpected) in 66.880 (66.882) seconds   -- SurfaceForceTests
Executed 2 tests, with 0 failures (0 unexpected) in 3.232 (3.233) seconds      -- WorldMeshTests
Executed 13 tests, with 0 failures (0 unexpected) in 26.282 (26.284) seconds   -- WorldTests
Executed 260 tests, with 12 failures (0 unexpected) in 2255.179 (2255.211) seconds -- All tests
```

（套件名与 `Executed` 行的对应关系按日志里 `Test Suite 'X' started/passed/failed` 与紧随其后的
`Executed` 行顺序逐一核对得出，见上面 `grep -n "Test Suite '.*' \(started\|passed\|failed\)"` 与
`grep -n "Executed"` 两次输出的行号对应关系。）
