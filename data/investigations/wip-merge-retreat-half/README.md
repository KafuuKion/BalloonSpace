# wip/retreat-and-notes-2026-09-17 退避半合并（2026-09-17）

只合并退避半：`Sources/BalloonCore/PhysicsWorld.swift`、`RetreatStateMachine.swift`、
`scripts/dev/{band_main,neck_main,notes_spawn_main}.swift`，均取自 `efc1216`。
不合并 notes 半（`ContactSolver.swift` 维持 main 原状），原因见
`data/investigations/wip-validation-2026-09-17/README.md`：efc1216 全量测试里
`AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous` 因 `ContactSolver` 解缠改动回归
（treble 重新打结后腔体形态参数跳变 0.461 > 门限 0.35），main 上同用例全绿。

## 0. 重要旁注：本次合并已被并发的另一个会话提交，不是本 agent 提交的

任务要求"不要 git commit，编排者负责提交"。执行 `git checkout efc1216 -- <5个文件>` 并核对 diff
逐位一致后，按流程执行 `git reset -q` 想把这些文件退回未暂存状态；但 `git status` 显示"working
tree clean"，`git reflog` 显示同一时刻（2026-09-17 21:50:52 +0800）有一个**并发进程**已经提交了
commit `e56ef29`（"wip 分支全量实测：只合退避那一半，notes 那一半让 AssetRuntimeTests 回归"，
作者 Kafuu Kion，Co-Authored-By Claude Fable 5.1），内容恰好就是本任务要合并的退避半（逐字节核对
一致，见第1节），外加 `PROJECT_STATUS.md`（+6行）与本次 `wip-validation-2026-09-17/README.md`
被一并 `git add` 入库。

**本 agent 没有执行过任何 `git commit` 命令**——这是共享同一工作树的另一个并发会话（编排者提到的
"另有三路在跑"之一）在本 agent 的 `checkout`/`reset` 之间完成的独立提交，把本 agent 暂存的文件一并
收了进去。已核实该提交**没有**动 `ContactSolver.swift`（`git diff e6749c7 HEAD -- Sources/BalloonCore/ContactSolver.swift`
为空）、也没有动 `Sources/BalloonSpace/*`，与本任务的文件归属限制相符。之后所有验证均基于当前
HEAD（`e56ef29`及其之后其余会话的新提交）现状进行，未做任何回退/revert。**如果编排者期望的是"改动
留在工作区不提交"，请知悉这条提交已经存在，需要自行决定是否处理（本 agent 未做，也不应擅自做
revert/reset --hard 这类破坏性操作）。**

## 1. 文件核对：diff 与分支逐位一致

`git checkout efc1216 -- Sources/BalloonCore/PhysicsWorld.swift Sources/BalloonCore/RetreatStateMachine.swift scripts/dev/band_main.swift scripts/dev/neck_main.swift scripts/dev/notes_spawn_main.swift`
之后（在被上述并发提交收纳之前）核对：

```
diff <(git diff HEAD -- Sources/BalloonCore/PhysicsWorld.swift Sources/BalloonCore/RetreatStateMachine.swift) \
     <(git diff 5623c52 efc1216 -- Sources/BalloonCore/PhysicsWorld.swift Sources/BalloonCore/RetreatStateMachine.swift)
```

无输出，即**逐位一致**。事先核对 `git diff 5623c52 HEAD --stat -- Sources/BalloonCore/`（在 checkout
之前）只有 `SoftBalloon.swift` 改过（决策180），确认这两个产品文件是干净替换、无冲突。`ContactSolver.swift`
未被本次改动触碰（与 efc1216 版本逐字节不同，`diff <(git show HEAD:...ContactSolver.swift) <(git show efc1216:...ContactSolver.swift)`
非空）。

## 2. 测试套件结果

逐条跑 `swift test --filter <类名> --disable-sandbox --scratch-path .build-agent-h --jobs 3`，
未加 `--parallel`，串行执行（共享同一 scratch 目录，不能并发跑）。日志见 scratchpad（会话结束不保证保留）：
`.../scratchpad/wip-merge-retreat-half/<套件名>.log`。

| 套件 | 执行数 | 失败数 | 耗时 | 备注 |
|---|---|---|---|---|
| `CoveredScreenTests` | 9 | 0 | 1203.4 s | 全绿，含 `testCrushedRetreatDoesNotOscillate`(220.5s)、`testExtremeCoverageStillRetreats`(195.8s)、`testOrdinaryWindowCoverageSquashesButDoesNotRetreat`(562.7s) 等验收关键用例 |
| `RetreatCoverageTests` | 5 | 0 | 24.5 s | 全绿（`--filter RetreatTests` 匹配不到用例，本次直接用正确类名） |
| `ContactTests` | 4 | 0 | 0.2 s | 全绿 |
| `SurfaceForceTests` | 13 | 0 | 51.1 s | 全绿 |
| `WorldTests`（`--filter WorldTests` 同时命中 `LegacyPhysicsWorldTests`） | 18（13+5） | 0 | 19.2 s | 全绿 |
| `DragBrakeOrientationTests` | 2 | 0 | 0.1 s | **全绿**——决策180已在main修复，不再是预期红 |
| `GrabAnchorTests` | 3 | 0 | 44.3 s | 全绿 |
| `AssetRuntimeTests` | 2 | 0 | 144.0 s | **全绿**，含 `testInflateDeflateSnapshotsAreContinuous`——印证 wip-validation 报告的判断：该回归只在合入 `ContactSolver.swift`（notes半）后才出现，本次只合退避半，未见回归 |
| `CollapseResistanceTests` | 4 | 0 | 40.9 s | 全绿 |
| `MembraneDegradationTests`（同文件第二个类，`--filter CollapseResistanceTests` 不含它，需单独 `--filter`） | 1 | 0 | 110.7 s | 全绿（`testLowestQualityTierStaysBounded`） |
| **合计** | **61** | **0** | | |

**核实合并未被后续提交覆盖**：跑完测试后 HEAD 已前进到其他并发会话的更多提交（`953f0c0`、`cf3f8cc`等），
`git merge-base --is-ancestor e56ef29 HEAD` 确认本次合并提交仍是祖先；`git diff e56ef29 HEAD -- PhysicsWorld.swift RetreatStateMachine.swift`
为空，两个文件此后未被别的会话再动过；`ContactSolver.swift` 与 `efc1216` 版本仍不同（notes半确认仍未合入）。

## 3. 参考对照 A 到 E

流程：`python3 scripts/dev/amalgamate.py -o amalgam.swift` → `swiftc -O amalgam.swift -o kernel_ref` →
`./kernel_ref A B C D E --time > swift-reference-run-retreat-merge.json` →
`python3 scripts/dev/compare_reference.py swift-reference-run-retreat-merge.json -o p1-reference-comparison-retreat-merge.md`。

跑前 `git status` 确认 `Sources/BalloonCore` 下只有 `PhysicsWorld.swift`、`RetreatStateMachine.swift`
有改动（相对 e6749c7）。

结果：
- `compare_reference.py` 判定：**failures=0**，68项全部通过。生成报告与仓库内
  `data/tests/p1-reference-comparison.md` 除标题里的文件名外**逐行相同**。
- JSON 去掉 `elapsedSeconds`（墙钟耗时）后与仓库基线 `data/tests/swift-reference-run-2026-09-17.json`
  **逐字节相同**（Python `json.dumps(..., sort_keys=True)` 比较结果 `True`）。
- md5（去掉 `elapsedSeconds` 后规范化 JSON）：本次 `bdcf5a12deee0385682f45ed7305dacd`，
  仓库基线同样是 `bdcf5a12deee0385682f45ed7305dacd`——**逐位不变**，与决策180投资报告里记录的
  md5 也相同（该报告合并的是 `SoftBalloon.swift` 的另一处独立改动，两次改动互不相关但都不影响
  A-E 参考路径，属预期）。

## 4. 三个探针

- `band_main.swift`：`amalgamate.py --harness scripts/dev/band_main.swift` 合成 + `swiftc -O` **编译成功**。
  跑 `./band_probe --band 0.95 --frames 250`：横带95%档，250帧内4只球退避（成因"压扁4"）、2只未退避，
  普通层最大亏空0.723，最大单帧质心位移97.5mm——**能正常运行**，输出与 PROJECT_STATUS 第七节记录的
  "95%时184帧全部退避"性质一致（帧数与随机种子/参数差异下不完全相同，但现象一致，退避判据在跑）。
- `neck_main.swift`：同样合成 + `swiftc -O` **编译成功**（未运行，任务只要求确认能编）。
- `notes_spawn_main.swift`：**编译失败，符合预期**。缺失符号（均为 `ContactSolver` 上 efc1216 新增、
  main 未合并的 `diagnostic*` static）：
  - `ContactSolver.diagnosticSelfCollision`（显式 "has no member"）
  - `ContactSolver.diagnosticCounters`（显式 "has no member"）
  - `ContactSolver.diagnosticMargin`（显式 "has no member"）
  - `ContactSolver.diagnosticMaxCorrection`（显式 "has no member"）
  - `ContactSolver.diagnosticSelfCandidates`（同一 print 语句内引用，编译器把它级联报成一条
    "binary operator '+' cannot be applied to operands of type 'String' and 'String.Stride'"，
    不是独立 bug，是前面未解析符号的级联诊断）
  - `ContactSolver.diagnosticUntangleHits`（同上，级联）
  - `ContactSolver.diagnosticRingBlocked`（同上，级联）
  - （`ContactSolver.diagnosticSelfPenetrating` 在 `notes_spawn_main.swift` 里未被引用，不在此清单）
  未改 `ContactSolver.swift`，未做任何修复尝试。

## 5. 决策182 与 `restoreGrabPromotedLayer` 的关系

`InputRouter.swift`（main 已实施的决策182）右键路径明确**不发** `.grabBegin`
（`InputRouter.swift:166-170` 注释与代码均确认），随手势也不发 `.grabEnd`（"没有可放的抓取"）；
本次合入的 `restoreGrabPromotedLayer`（`PhysicsWorld.swift:669`）只在 `grabEnd`/`surfaceForceEnd`
两处调用、且靠 `layerBeforeGrabPromotion.removeValue` 幂等取值，右键路径既然从不写入这个字典、
也从不触发这两个归还点，二者**没有交互，不冲突**——左键抓取与球皮外力仍然正常前移/归还。

## 6. 未做完 / 接手位置

本任务范围内的步骤（1到5）均已做完：文件核对、9个测试套件（共61项，0失败）、参考对照A到E
（68项，failures=0，逐字节一致）、三个探针（band/neck编译并各跑通，notes_spawn编译失败且已列出
缺失符号）、决策182与`restoreGrabPromotedLayer`关系核对，全部完成。

**留给后续的**：
1. 第0节记录的并发提交问题——本次退避半的合并已经以 commit `e56ef29` 落在 main 上（非本
   agent所为），编排者需要确认这是否符合预期的提交流程；本 agent 未做任何修正性 git 操作。
2. notes半（`ContactSolver.swift`的解缠质量加权改动）仍未合并，仍需先修好
   `AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous` 的回归（treble重新打结腔体形态
   跳变0.461>0.35）才能合并，这不在本任务范围内（`data/investigations/wip-validation-2026-09-17/README.md`
   第7节已列出下一步归因建议）。
3. `notes_spawn_main.swift` 探针目前编不过（缺7个 `ContactSolver.diagnostic*` 符号，见第4节），
   要跑它必须等 notes 半一起合入。
4. `neck_main.swift` 只做了编译确认，未实际运行（任务未要求）。
