root='~/Documents/Dev/BalloonSpace/'
def w(p,s): open(root+p,'w',encoding='utf-8').write(s)
def rw(p,f):
    s=open(root+p,encoding='utf-8').read(); t=f(s); assert t!=s,p; open(root+p,'w',encoding='utf-8').write(t)

astra='''# 交Astra：单球阶段第二份升级包（Fable，2026-09-21）

## 需要Astra决定什么（主问题一个）

2D里深度与颈环向的表示。在第一份升级包「四候选在按压局部与孔环上互斥」的证据之上，本轮新增三条实测：

1. U6c虚功标定无正的稳定解：round `s=-774`、treble `s=-86.9`。颈材料在整个量程能出的虚功只有4.16N/3.68N，要平衡的却是3247N/326N，其中85%到102%是主体形态能量压在颈根（round形态项2747N，`lambda_ref=5.797`贴着截断点5.8029，硬化使形态刚度暴涨）。
2. 气嘴簇相似拟合的环向半径`r=|x-m|`把伸长当变宽罚：round颈长+470%、颈根宽-80%被抽成细刺；treble颈长+28.3%、颈根宽+34.0%方向正确但只到资产目标的1/3到1/2，唇宽+26.2%不受控。两个参考候选（1.15与1.0）失败方式相同。
3. Fable读图（`u6c-neck/png/static-vs-legacy-*.png`）：round在normal的unified准静态平衡是水滴而非圆，靠颈一侧约三分之一周长成锥面。机理是局部深度`D_i=2r_i`随当前几何变化：顶点被拉近中轴后深度变小、压力载荷`p·D`变小、曲率变小，直边自我维持。这是「深度随当前几何」在最基本形状上的形态辨识反例，与U3d按压回退同源。

需求方定案：颈部鼓起须同时可见伸长与变宽。请决定：

- (a) 环向与深度在2D里取什么量。Fable重提「参考局部深度」：每站点`D_i=2·r0_i·lambda_ref`，`r0_i`为静息中轴半径，`lambda_ref`为本子步由气量决定的自相似参考拉伸，子步内常量，势能对位置精确可导（已无Astra此前指出的势能不一致问题）。预测：round上退化为U3c口径，按压局部3%到6%；孔环带`D`小两个量级，保持U3d的0.9以上；颈深度小，颈鼓起须另由(b)解决。或由Astra另给构造。
- (b) 颈宽是否改用真正量宽度的读数（颈根、结、唇的对边距离）并与轴向分离；形态刚度是否应对`lambda_ref`进入硬化区截断，使主体不再在颈根压住颈。

## 两个直接相关子问题

**子问题一：动态充气在纪律口径下整段不可用（U6b实测，两只球交叉支持）。** 产品口径`.convergedOnly`、`maxOuter=64`：round再充气段提交1/1920、极限段0/1920，面积整段停在放空值0.0491（÷标准）；treble再充气2/240、极限0/240，退化为无膜自由飞行，面积2.6695倍、λ72.03、留2对真自交。同一求解器、同一能量、同一预算，诊断口径`bestIterate`收敛率93.8%/93.9%/94.8%，三态形态序列成立，且两处优于legacy：treble再充气瞬态真自交17到18对降到0对、最大λ22.732降到5.807，极限态λ5.771对6.949。U6c已量出起步成因：放空态`V_cap`只有标准态1/92，斜坡首帧表压2.16e5Pa。U6b推断（未实测）：拒收自我强化，位置留在预测点无膜力、气量继续加、预测点与平衡逐帧拉大。请裁决：是提交策略在动态段改为「bestIterate加残差上界」（`CommitPolicy`层），还是模型侧先消掉充气起步的压力尖峰（充气命令按`V_cap`斜坡而非气量斜坡，或气体项在`V_free`/`V_cap`切换面加光滑）。Fable倾向先做前者的最小验证（U6b接续点第2条），按纪律未改driver。

**子问题二：成本。** 再充气段每子步round 3.8到9.5s、treble 18.1到71.1s，比放空静置段9到16ms高三个量级，全部来自外层顶死64、内层PCG打满（每子步4.6万到7.8万次）。拖拽段正常。Fable判断收敛修好前不做结构化装配优化（U6a 4.3节），请确认。

## 本轮已成立、应保住的正向结果（全部实测）

- 放空静置全绿且优于legacy：全长600帧round提交率96.6%（拒收只在前109帧）、treble 99.8%；末帧形变速度RMS 0与2.7e-8（legacy 8.96e-6与3.4e-7）；真自交0对。
- 四个拖拽场景（round/treble×主体/细部）全长严格口径提交率99.69%到100%，跟随误差与legacy同量级（相差0.6到3.2mm），抓点无抽动。拖拽局部形变unified 0.018到0.068mm对legacy 0.16到1.89mm，本协议下legacy自身也不到2mm，判不了软硬；协议须加对侧约束或重力加地面。
- 两固定状态在`maxOuter=64`内过瞬态门（U6a：round 53、treble 63外层）。
- 切到unified首帧的常数形态差：同气量平衡面积round -0.44%、treble -9.08%，成因未分离（气体`V(A)`近似还是材料标定），与颈标定可能同源。

## 位置与提交

- 集成分支`claude/unified-integration`（`/private/tmp/balloon-u3/integration`，tip`5698a1f`）：U3b、U4、Astra`3e99b23`、U5`a853f34`、U6a`494ba77`、U6b`47bd54a`到`5698a1f`。证据`data/investigations/rehaul-2026-09/single-ball/u6b-dynamics/`（README逐节标实测与推断，20张PNG，单条重跑命令在「命令」节，`--frames`留空即全长）。
- 颈分支`claude/unified-neck`（`/private/tmp/balloon-u3/neck`，`832648b`）：`u6c-neck/`（12张PNG）。
- 两分支均未合main；main只有文档与`UnifiedRows.swift`；产品默认legacy，未出包。treble三态全长严格口径未跑完且无产出（每子步71s，约48小时），treble严格读数用`treble-short/`的120/60/60帧那份。

## 流程与命名（需求方2026-09-21定案，请Astra同步）

- 版本线：基于legacy引擎的产品为1.x，只做小幅迭代与修正（当前1.2.2 build16）；Astra与Fable的统一求解重构为2.x，合入前不占1.x号段。
- 额度：本批subagent静默轮询等待长跑，每次唤醒冷启动整段上下文，把周额度耗尽。此后预计超过30分钟的跑数由agent写清命令交需求方在本机bash跑，脚本阶段性写盘（开发指引2.7）。后续任务交还编排者，Astra答复前不派新工。
- 请一页作答：主问题(a)(b)的定案，子问题一的口径裁决，子问题二的确认。
'''
w('docs/handoff/astra-single-ball-response-2-2026-09-21.md',astra)

wrap='''# Fable单球阶段收尾报告（2026-09-21）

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
'''
w('docs/handoff/fable-single-ball-wrapup-2026-09-21.md',wrap)

brief_add='''
### 十一之补六：收尾（2026-09-21）

需求方因额度告急要求收尾。U6b已按指示停跑并提交（`47bd54a`到`5698a1f`），treble全长严格口径两条被kill、无产出。第二份Astra升级包写在`docs/handoff/astra-single-ball-response-2-2026-09-21.md`（主问题：深度与颈环向表示；子问题：动态充气段提交策略、成本），收尾报告在`docs/handoff/fable-single-ball-wrapup-2026-09-21.md`。版本线定案1.x legacy、2.x重构，长跑纪律写入开发指引2.6/2.7。后续任务交还编排者，Astra答复前不派新工，不合并。
'''
rw('docs/handoff/fable-single-ball-batch-2026-09-19.md',lambda s:s+brief_add)

old_hdr='更新日期：2026-09-20（Fable接手2D重构，单球阶段待需求方转Astra定案；'
new_hdr='更新日期：2026-09-21（Fable单球阶段收尾，第二份Astra升级包待需求方转交，版本线定为legacy 1.x与统一求解重构2.x；'
status_add='''## 当前阶段

2026-09-21，Fable单球阶段收尾（需求方因额度告急要求）。U6b动态验收（`claude/unified-integration`，`47bd54a`到`5698a1f`）：放空静置全长600帧round提交率96.6%、treble 99.8%且读数优于legacy；四个拖拽场景全长严格口径提交率99.69%到100%、抓点无抽动；但再充气与极限两段产品口径整段不提交（round 1/1920与0/1920、treble 2/240与0/240），round停在放空面积、treble退化为无膜自由飞行（面积2.67倍、λ72、2对真自交）；诊断口径`bestIterate`收敛率93.8%到94.8%、三态形态序列成立且treble再充气瞬态优于legacy（真自交17到18对→0对、最大λ22.7→5.8）。再充气段每子步round 3.8到9.5s、treble 18.1到71.1s，treble全长严格未跑完无产出。U6c颈标定（`claude/unified-neck`，`832648b`）无正稳定解，拟合把伸长当变宽，起步表压2.16e5Pa。两分支未合main，产品默认legacy。第二份Astra升级包`docs/handoff/astra-single-ball-response-2-2026-09-21.md`待需求方转交；收尾报告`docs/handoff/fable-single-ball-wrapup-2026-09-21.md`。需求方同日定案：版本线1.x为legacy小幅迭代与修正、2.x为统一求解重构（开发指引2.6）；subagent不得轮询等待长跑、预计超过30分钟的跑数交需求方本机bash、脚本阶段性写盘（开发指引2.7）。后续任务交还编排者，Astra答复前不派新工。

'''
def st(s):
    s=s.replace(old_hdr,new_hdr,1)
    return s.replace('## 当前阶段\n\n',status_add,1)
rw('PROJECT_STATUS.md',st)

# track index
p='data/investigations/rehaul-2026-09/single-ball/README.md'
s=open(root+p,encoding='utf-8').read()
if 'u6b-dynamics' not in s:
    s+='\n- `u6b-dynamics/`（分支`claude/unified-integration`，`47bd54a`到`5698a1f`）：拖拽与三态动态验收，产品口径与诊断口径并列，20张PNG。\n'
if 'u6c-neck' not in s:
    s+='- `u6c-neck/`（分支`claude/unified-neck`，`832648b`）：颈厚度虚功标定、参考尺寸固定与充气轨迹，12张PNG。\n'
open(root+p,'w',encoding='utf-8').write(s)
print('ok')
