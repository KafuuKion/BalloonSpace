# Fable单球阶段收尾报告（2026-09-21）

## 结论

静态两状态收敛、放空静置与四个拖拽场景在产品口径下可用；动态充气两段在纪律口径下整段不提交，颈厚度标定无正解，round在normal已成水滴。模型表示（深度与颈环向）与动态段提交策略两个问题已写成第二份Astra升级包`docs/handoff/astra-single-ball-response-2-2026-09-21.md`，等需求方转交。U6b与U6c均未合main，产品默认legacy，未出包，未改`WorldCommand`、`WorldSnapshot`与资产。按需求方指示，后续任务交还编排者，Astra答复前不派新工。

## 各轨最终状态

|轨|分支与tip|结论（实测）|
|---|---|---|
|U1能量与求解核心|`worktree-agent-aed456a7c59210e6d` `7dbe1a2`|四能量项梯度、刚体不变量、松紧切换、活塞oracle全绿；暴露2D缺环向三条红|
|U2世界钩子|`worktree-agent-a08ad8c0200014f1b` `da29960`|legacy逐位不变三件证据成立，S1到S6基线存档|
|U3a/U3c/U3d环向与深度候选|同U1分支 `fe2cd8b`/`64ce5c6`/`1385968`|四候选在按压局部与孔环上互斥，见第一份升级包|
|U3b/U4集成与内层精确解|`claude/unified-integration` `d2fbbaf`/`7b824f7`|driver接通、legacy逐位不变；内层改PCG加active-set后S1到S6收敛0→58.4%|
|Astra精确拟合链式梯度|`codex/unified-fit-gradient` `3e99b23`|能量套件9/9，两种legacy md5不变|
|U5横向几何刚度|集成分支 `a853f34`|treble末残差5842→0.023N，梯度增长100%来自孔环带边v125-v126|
|U6a收敛预算与容差|集成分支 `494ba77`|round 53、treble 63外层首次同时在`maxOuter=64`内过门；坏实现同规则判红|
|U6b拖拽与三态动态验收|集成分支 `47bd54a`到`5698a1f`|放空静置与拖拽绿；再充气与极限产品口径红、诊断口径绿；11项测试0失败|
|U6c颈厚度标定与充气轨迹|`claude/unified-neck` `832648b`|无正稳定解（`s=-774`/`-86.9`）；拟合把伸长当变宽；起步表压2.16e5Pa；19项18绿1红（差分噪声下界）|

## 本批验收（`BEHAVIOR-ACCEPTANCE`口径，产品口径`.convergedOnly`判定）

- **绿**：放空后小、软、静置不颤动（round提交率96.6%、treble 99.8%，读数优于legacy）；膜不在抓点抽动；正常抓取力有界（0.26到1.03N）。
- **红**：再充气回到标准形态（round 1/1920、treble 2/240提交）；标准到极限连续（0/1920、0/240）；充气后形状可辨识与不自交（treble严格口径末帧2对真自交，λ72）。诊断口径下这四条为绿或黄，且treble再充气瞬态优于legacy（真自交17到18对→0对，最大λ22.732→5.807）。
- **黄（协议分辨率不够）**：拖拽局部形变（unified 0.018到0.068mm对legacy 0.16到1.89mm，legacy自身也不到2mm）；松手回弹（unified松手前后形态一位不动，无可观察瞬态）。

Fable读图（`u6b-dynamics/plots/treble-best-full-S457-centered.png`）：诊断口径下treble三态序列成立，再充气与极限帧的三叶、气嘴、孔环都在；叶间凹陷比legacy浅，极限帧顶部有一处小锯齿，孔环偏小。U6b「可辨识但与关键形态RMS差一个量级（0.27到10.37mm对0.098到1.13mm）」的说法成立。

## 成本（实测，非空载机器，只能同列相比）

|段|unified每子步中位|legacy|
|---|---|---|
|放空静置|9到16ms|0.25ms|
|拖拽|18到26ms（U4量）|0.15ms|
|再充气round/treble|3.8到9.5s／18.1到71.1s|0.1到0.25ms|

再充气段的成本全部来自外层顶死64、内层PCG打满，是无用功；收敛修好前不做装配优化。

## 未跑完与未实测

- treble三态全长严格口径未跑完且无产出（探针只在场景组结束时写盘，被收尾指令kill）；treble严格读数用120/60/60帧那份，结论由round全长严格与treble缩短严格两个方向交叉支持。
- 「拒收自我强化」、常数形态差（round -0.44%、treble -9.08%）的成因分解、结构化装配收益均为推断。

## 额度事故与纠正

U6b为等待长跑每10分钟轮询一次，每次唤醒冷启动它整段无缓存上下文，实际消耗比它按token数的估算高出数百倍，是周额度告急的直接原因（工具面报它累计464,576 subagent tokens、333次工具调用、约21.6小时，该数不含缓存未命中的输入重读）。已写入规则：开发指引2.7（subagent不得轮询等长跑；预计超过30分钟的跑数交需求方本机bash；脚本阶段性写盘）、2.6（版本线1.x legacy小幅迭代、2.x统一求解重构），并同步到仓库`CLAUDE.md`与Fable编排交接包。按本轮约定未改外部自动记忆，需求方可自行决定是否把2.7写进`orchestration-rules-overnight.md`。

## 接续点（编排者持有，Astra答复前不派工）

1. 需求方把`docs/handoff/astra-single-ball-response-2-2026-09-21.md`转Astra；答复回来后先登记定案再决定是否派工。
2. 若Astra允许先验证提交策略假设：U6b接续点第2条的最小实验与命令在`u6b-dynamics/README.md`「命令」与「接续点」节，由需求方本机bash跑，`--frames 120,60,60`即可，round约2小时。
3. 若Astra要求先定位再充气段机理：用`u6a-convergence-tolerance/u6a_outer_budget_main.swift`换起始状态为`round/unified-S5.csv`第10、60、200帧，做单步诊断（逐外层Phi、真实梯度、回溯次数、活动约束数、中心差分核梯度）。
4. 拖拽验收协议改为「抓一端、另一端贴墙或第二抓点固定」或开重力加地面，再定「轻微局部凹陷」的量，这是需求方口径决定。
5. 不合并`claude/unified-integration`与`claude/unified-neck`到main；两worktree保留在`/private/tmp/balloon-u3/`，集成worktree里另一会话的`u6a-convergence-tolerance/logs/idle-commit-tests.log`有未提交改动，不属于本轨。
