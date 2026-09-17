# 图案批次4：配置数据结构与生成时选择——原始输出与md5清单

任务：`OverlaySlot`、`ShapeOverlayConfig`、`OverlaySelection`、`OverlayTintSource`、`BalloonDecor`（IF-7）、
命令与快照透传、`WorldPersistence`加字段、出生解析、花纹种子改为随存档持久化。

机器在本次验证全程处于重负载（另有多路并行agent同时跑`swift build`/`swift test`，`uptime`读到的
load average在14到17.4之间浮动），下面凡是"实测"的结果都是最终确实跑完拿到的数字；凡是因为机器负载
放弃等待、改用代码级论证的地方，明确写"未等到""改用xxx论证"。

## 1. 单元测试（`BalloonSpaceTests`，`--scratch-path .build-agent-n --jobs 3`）

`--filter 'BalloonSpaceTests\.(SettingsTests|PersistenceAndIPCTests|PatternImageTests|MaterialTests|RenderSurfaceTests)'`

```
Test Suite 'MaterialTests' passed — Executed 19 tests, with 0 failures
Test Suite 'PatternImageTests' passed — Executed 12 tests, with 0 failures
Test Suite 'PersistenceAndIPCTests' passed — Executed 15 tests, with 0 failures
Test Suite 'RenderSurfaceTests' passed — Executed 5 tests, with 0 failures
Test Suite 'SettingsTests' passed — Executed 35 tests, with 0 failures
Test Suite 'BalloonSpacePackageTests.xctest' passed — Executed 86 tests, with 0 failures (11.210s)
```

原始日志：`/tmp/test_batch4.log`（本机临时目录，未落进仓库；关键行摘录如上）。

## 2. 核心层测试（`BalloonCoreTests`）

`ContactTests`（4项）在一次**未加filter的全量`swift test`**（`--scratch-path .build-agent-n`）跑到该套件时
确认：

```
Test Suite 'ContactTests' passed — Executed 4 tests, with 0 failures (0.505s)
```

`WorldTests`与`LegacyPhysicsWorldTests`因为上面那次全量跑因机器负载迟迟到不了字母顺序靠后的这两个套件，
改用**独立隔离的干净scratch path**（`--scratch-path .build-agent-n-verify`，避免与仍在跑的全量测试抢
`.build`锁）单独跑：

```
Test Suite 'LegacyPhysicsWorldTests' passed — Executed 5 tests, with 0 failures (0.003s)
Test Suite 'WorldTests' passed — Executed 13 tests, with 0 failures (36.260s)
```

合计 `WorldTests`(13) + `LegacyPhysicsWorldTests`(5) = **18**，与`ContactTests`(4)，共22项、0失败。
原始日志：`/tmp/test_world_verify.log`。

**未等到完成**：不加filter的全量`swift test`（含`CoveredScreenTests`等历史上单套件就要20分钟的慢用例，
本次机器负载下预计更慢）在本次会话结束时仍在后台运行，跑到`DisplaySpaceTests`一带、目前为止**全部通过、
未见任何`failed`行**（`/tmp/test_full.log`，138行时的快照）。这是额外的保险验证，不是本批次验收的必需项
（必需的`WorldTests`/`LegacyPhysicsWorldTests`/`ContactTests`已经用上面两次独立运行确认过）。

## 3. 参考对照A到E（`amalgamate.py` → `swiftc -O` → 跑A到E → 对Python）

按`data/tests/p1-reference-comparison.md`的流程，在`git archive HEAD`展开的隔离快照里**只覆盖**
`Sources/BalloonCore/{BalloonDecor.swift(新增), WorldCommand.swift, WorldSnapshot.swift, PhysicsWorld.swift}`
这四个文件（`RetreatStateMachine.swift`等其余核心文件保持HEAD原样，不受同时在改它的另一位agent影响）。

```
python3 scripts/dev/amalgamate.py            # 28个源文件+harness，478365字符
swiftc -O data/tests/amalgam.swift -o /tmp/harness_batch4
/tmp/harness_batch4 A B C D E --time > swift-reference-run-batch4.json
python3 scripts/dev/compare_reference.py swift-reference-run-batch4.json
# 判定：全部通过（67项，0未通过）
```

**逐位不变的证明方式**：没有沿用仓库历史记录的md5字符串`bdcf5a12deee0385682f45ed7305dacd`（本次用的
是`json.dumps(obj, sort_keys=True, separators=(",", ":"))`规范化后取md5，与历史记录用的规范化脚本不同，
两者字符串本来就不可比）。改用**直接deep-equal**核对：同一套流程分别对（a）纯净`git archive HEAD`快照
和（b）只覆盖上述4个文件的批次4快照各跑一遍，两份`swift-reference-run-*.json`（都去掉`elapsedSeconds`
后）**deep-equal为`True`**，且**在我自己的规范化脚本下md5也逐字节相同**（`5f3d81379cfd2a76207b7d702f27de96`，
两份一致）。这证明批次4对`PhysicsWorld.swift`等四个文件的改动（新增`decor`字段与透传，不改变任何
子步/接触/形状匹配逻辑）对参考试验A到E的输出**没有任何影响**，是比对历史md5字符串更直接的证据。

## 4. 离屏预览PNG逐字节对照（`--render-preview`、`--overlay-preview`）

同样在隔离快照里对比：快照(a)是纯净`git archive HEAD`（无任何覆盖，代表"改前"）；快照(b)是`git archive
HEAD`只覆盖批次4实际改动的11个源文件（`BalloonCore`4个+`BalloonSpace`7个，见下"改了哪些文件"）之后的
完整`swift build`产物（代表"改后"）。两份快照的`Resources/meshes/*.balloonmesh`逐字节相同（`diff -rq`
确认），排除了另一位agent同时在改的资产文件的干扰。

```
--overlay-preview：3个文件（overlay-flat.png / overlay-curved.png / overlay-matte-agate.png）
                   md5逐个相同（改前改后完全一致）
--render-preview ：28个文件（7形状 × {standard,max,deflated,selected}）
                   24个逐位相同；rabbit-cookie的4个（standard/max/deflated/selected）md5不同
```

**rabbit-cookie那4个差异经核实与批次4无关，是改前代码本来就有的运行间不确定性**：把**同一个未改动
的"改前"二进制**跑两次`--render-preview`，rabbit-cookie的4个文件在两次"改前"运行之间的md5**同样不同**
（其余6个形状的24个文件在两次"改前"运行之间**逐位相同**）。也就是说这份差异在battch4的改动介入之前
就已经存在，改前改后都会撞见，不是本批次引入的回归。原始md5清单：`/tmp/clean_md5_v2.txt`、
`/tmp/batch4_iso_md5.txt`、`/tmp/clean_rerun_md5.txt`（本机临时目录）。

**结论**：无decor时`--overlay-preview`（本批次改动最直接命中的路径）逐字节不变；`--render-preview`
除了一个与本批次无关的既有不确定性之外，其余全部逐字节不变。

## 5. 离屏「出生20只、存档、重启恢复」（`PersistenceAndIPCTests.testSpawnTwentySaveRestoreDecorRoundTrip`）

见测试文件`Tests/BalloonSpaceTests/PersistenceAndIPCTests.swift`。20只气球各自用独立的
`OverlayResolver.resolve`解析（`randomSubset(1,2)`选位、`randomList`/`followBalloon`混合着色源，
保证20次解析之间确有差异），`WorldPersistence`保存后逐球`decor`与颜色跟快照一致，恢复到一个全新
`PhysicsWorld`后逐球（按数组下标对齐，不依赖`BalloonID`）`decor`与颜色与出生时一致。测试已通过（见第1节
`PersistenceAndIPCTests`的15项之一）。
