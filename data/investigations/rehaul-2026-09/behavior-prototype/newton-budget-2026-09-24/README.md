# Newton outer预算策略：复现、普查与原型实测（任务NB，2026-09-24）

日期2026-09-24至25，Claude Opus 5.5，worktree分支`claude/v2-newton-budget-2026-09-24`，基点集成分支`claude/v2-integ-p3acd-2026-09-24`的头`479169a`（main加P3-A摩擦、P3-C1层级、P3-D1气体）。设计文档是`docs/handoff/v2-newton-budget-policy-design-2026-09-24.md`，本目录是它的证据。本批没有改工作区里的`Kernel.swift`、`World.swift`、`WorldTests.swift`与任何其它源码：所有编译都在`$TMPDIR/balloon-v2-newton-budget/`里用`git archive 479169a`取出的副本上进行，原型改动是`arms/nb.py`对副本`World.swift`的改写，全文见`nb-arm.diff`（来源提交`479169a`）。逐位门与动态都在`VECLIB_MAXIMUM_THREADS=1`下运行，P3-A的runner用Accelerate后端（与P3-A相同），P-STRUCT的harness用portable后端（与P-STRUCT相同），WorldTests用Accelerate后端加`SWIFT_DETERMINISTIC_HASHING=1`。同机另有全量红控在跑，本批一次只跑一个进程，单条命令不超过约4分钟。

## 结论摘要

- **复现。** FD5规定挤压在球间与窗口滑块100/100（μ_cap=24.75）下，`479169a`上与P3-A记录逐值相同地在第75帧以`seedTriangleInfeasible`（拆到深度3）失败。第74帧第二子步的岛用满8次仍未收敛（最后修正6.6μm；按预算64还需6次，q依次69.0、96.1、69.4、21.6、4.16、0.776，先升后降，属于隆起），第75帧第一子步的岛8次outer的修正在0.24m到0.013m之间来回，每步被三角可行限步截到0.005到0.56，这8步把B的一个三角（11号）的面积比从0.39压到0.091后照常提交。接受检查只要求三角有向面积不低于参考的1e-10倍、路径不接触，不看收敛，所以放过了它。提交的未收敛点经v=(x1-x0)/h带着约1.3m/s的局部顶点速度进入下一段，seed在h下因A的0号三角（起点面积比0.79，首根0.87）不可行，在h/2、h/4、h/8下惯性预测y把B的这个三角分别推到翻转前的0.23、0.40、0.82处（`fd5/`，seed记录的`scale`是0.9倍的首根），拆分不能消除已经提交的速度。同一段在预算64与(e)中提交的B最小面积比是0.391与0.392。预算64时同一段在第14次outer之后进入周期2的循环（整步修正15μm与8μm交替，q≈4.4e4与2.6e4，来自滑移项），64次也不收敛，但提交的点离循环很近，run完成。
- **D13回弹。** 当前代码（有滑移状态预测）在预算8下e=0.13486，与预算64和更准确解（容差1e-9m、预算64）相同；任务所引的e=0.290与账本多出0.77倍KE0是加预测之前的数字，本批在`479169a`上加P3-A红控RA13（关掉预测）复现为e=0.29010、残差+0.768倍KE0，预算64时e=0.13486。
- **普查（基线，32条动态加75个会步进的WorldTests门）。** 动态中43759次island求解有762次用满8次，其中489次未收敛照常提交，落在478个段；WorldTests的34434次求解有257次用满、164次未收敛（30个门）。未收敛者末次q（最大修正与1e-7m之比，有摩擦时取滑移修正与1e-3ε之比的较大者）的中位多在1到100之间，最大到FD5的6.3e7；没有一次是末步已在容差内（末次q都大于1）。P-STRUCT的6个场景的数与P-STRUCT逐项相同（5只1129次求解163次用满、113次未收敛）。
- **未收敛的形态。** 三类：(1)活跃集变化（接触行进入10μm激活带、摩擦粘滑切换）使q在下降途中跳升；(2)「隆起」：整步修正先增后减（如4、8、14、19、19、14、8），与h无关，在单球与5只的首段、多种形状落地中常见；(3)慢线性尾部，比率0.67到0.955，h减半后变快（heart max首段h时0.67、h/8时0.52），GS11气体结口事件与W66的尾部比率0.955与0.72。FD5那一段是第四类：摩擦滑移项驱动的周期2循环。
- **候选实测**（`summaries/policy-table.md`、`physcompare-acc.log`、`cost.log`）：(a)用尽即拆分使13/32条run在拆到深度3后失败，多数是与h无关的隆起；(b)几何比继续（ρ=0.7、0.9）因活跃集跳升与隆起有192到207个段被拆分，ρ=0.7有1条run失败；(c)按速率预测延长有140个拆分、2条run失败；(d)Newton减量证书放行207个未收敛岛；(e)无条件延长到32次、仍不收敛才拆分：32条全部完成，0个未收敛提交，只拆2个段（FD5的周期2循环与5只的一次与预算无关的seed三角不可行），单岛最多32次，与预算64参照除FD5第75帧起外逐值相同（`compare-results.py`，只有P-STRUCT记录里的墙钟字段不同）；(f)延长到64次加停滞判据（最近8次q的最小值不低于前8次的一半即拆分）：32条完成，拆5个段，FD5那一段在第18次拆分。
- **成本**（不改数值的P-STRUCT计量，portable，诊断关，退休指令数）：(e)对基线全场景指令1只1.002、2只1.002、3只1.022、5只1.071、两球相撞1.006、挤压1.116倍；每帧最坏指令1只1.21、3只1.27、5只1.40、挤压1.75倍，每帧最坏outer 5只由38到65、挤压由16到36。P3-A的FD5 100/100每帧最坏CPU 180ms（基线在第75帧失败）。
- **门。** 在不触发（基线里没有用尽预算未收敛的岛）的71个会步进或不步进的WorldTests门中，跑了WorldTests的五个臂（(a)、(b)ρ=0.9、(e)取32与64、(f)）的输出都与基线逐行相同，(b)ρ=0.7、(c)、(d)没有跑WorldTests；触发的30个门中，(e)有4个变红（W1、W50、GS11、W66），(e)的上限取64时3个（W66变回与基线逐字相同），都是把旧规则写进判据的门，见设计文档第5节。
- **推荐**见设计文档：(e)「超过名义预算后继续到上限C=32，仍不收敛则段失败交拆分」，另加产品侧按世界时间补充的每球延长额度，失败按产品接入设计3.4节的3层拆分、F1、F2衔接。
- **审查补测**（设计文档「审查处理」，本README「审查补测」一节）：统一账本逐帧的正增量在正确实现上也存在（FD5最大2.0e-5J，与容差无关、随h约减半），NB5改为累计≤0加逐帧跳升≤1e-4J；每帧重置的32次池在两个场景用尽，改为容量64、每子步补16次的额度；RN5在NB1、NB3上抓不到，NB4加P-STRUCT 3只夹具；WorldTests在C=32下的16次用尽上限列成完整清单。

## 文件

- `build.sh <arm>`：从`479169a`取源码与数据，按臂改写后编译`friction`（P3-A的`FrictionMain.swift`）、`profile`（P-STRUCT的`ProfileMain.swift`与`ProfilerStub.swift`，取自main`615b860`，未改）与`world-tests`（`WorldTests.swift`）。臂：`base`（原样）、`nb`（`arms/nb.py`）、`ra13`与`nb-ra13`（先打集成分支的`phase3-integration-acd-2026-09-24/math/red-RA13.diff`，关掉滑移状态预测）。
- `arms/nb.py`：普查与策略。普查（`NB_CENSUS`）每个提交或失败的段写一行JSON：段起点、h、拆分深度、原因、每次island求解的outer数、停止原因、逐outer的q、修正最大值、Newton减量（按tol²·Σm/h²归一）、接受的步长、最后一个候选的可行比例、摩擦行数，提交态每球最小三角面积比；seed三角不可行时另写最差三角的比例与seed最大位移。策略（`NB_POLICY`）：`base`、`fail`（a）、`adaptive`（b，`NB_RHO`）、`predict`（c，`NB_WINDOW`）、`soft`与`NB_SOFT`（d）、`extend`（e）、`stagnation`（f，`NB_WINDOW`），上限`NB_CAP`；参照用`NB_BUDGET`（名义预算）与`NB_TOL`（位移容差）。未设任何旋钮时，`nb`臂的WorldTests输出与`base`臂逐字相同（`math/green-policy-base.log`对`math/green-base-dh.log`），FD5的逐帧记录与`base`臂逐值相同。
- `nb-arm.diff`：`nb`臂对`479169a`的`World.swift`的改动全文。
- `run-nb.sh <arm> <label> <run>`、`run-set.sh <label> dynamics|worldtests`：单条run与整套（32条动态，或逐门的WorldTests）。帧记录与普查写在`$TMPDIR/balloon-v2-newton-budget/results/<label>/`（约0.9GB，不入库）。
- `census.py`、`censustable.py`、`summarize.py`、`policytable.py`、`physcompare.py`、`gatecompare.py`、`cost.py`：汇总脚本，产物在`summaries/`与`math/`。
- 审查补测的脚本：`ledgerstep.py`（统一账本逐帧增量与NB5新判据）、`poolsim.py`（每球延长需求与额度规则重放）、`rn5sim.py`（RN5在普查上的重放）、`exhausted.py`（用尽上限的求解清单），日志`summaries/ledgerstep.log`、`poolsim.log`、`rn5sim.log`、`exhausted.log`。
- `summaries/`：`census-base.md`与`census-worldtests-base.md`（普查表）、`census-<label>.jsonl`（每条run一行的普查摘要）、`policy-table.md`（策略对照）、`physcompare-acc.log/json`（对更准确解的偏差）、`cost.log/json`（成本）、`gatecompare.log`（逐门对照）、`rebound-0.04-2-ra13-*.census.ndjson`。
- `fd5/`：FD5 100/100在基线、预算64、(b)、(e)、(e)取64、(f)下的普查全文与结束行。
- `math/`：WorldTests日志。`green-base-dh.log`为`base`臂整体运行（与集成分支`phase3-integration-acd-2026-09-24/math/green-dh.log`逐字相同，101/101），`green-<label>.log`为`nb`臂逐门运行的拼接。

## 复现命令

在本worktree根目录（任一含`479169a`的checkout均可，编译不读工作区源码）：

```
D=data/investigations/rehaul-2026-09/behavior-prototype/newton-budget-2026-09-24
bash $D/build.sh base && bash $D/build.sh nb && bash $D/build.sh nb-ra13          # 各约3分钟
bash $D/run-nb.sh base base squeeze-b100w100                                        # FD5 100/100：第75帧失败，约4s
NB_CENSUS=1 bash $D/run-nb.sh nb policy-base squeeze-b100w100                       # 同一run加普查
bash $D/run-set.sh policy-base dynamics && bash $D/run-set.sh policy-base worldtests    # 基线普查，约4分钟与1分钟
NB_POLICY=extend NB_CAP=32 bash $D/run-set.sh extend32 dynamics                     # (e)，约3.5分钟
NB_POLICY=extend NB_CAP=32 bash $D/run-set.sh extend32 worldtests                   # 约1分钟
NB_POLICY=stagnation NB_CAP=64 NB_WINDOW=8 bash $D/run-set.sh stag64 dynamics       # (f)
NB_BUDGET=64 bash $D/run-set.sh ref-b64 dynamics; NB_BUDGET=64 NB_TOL=1e-9 bash $D/run-set.sh ref-acc dynamics   # 参照
NB_POLICY=fail bash $D/run-set.sh fail dynamics; NB_POLICY=adaptive NB_CAP=64 NB_RHO=0.9 bash $D/run-set.sh adaptive-r09 dynamics
NB_POLICY=predict NB_CAP=64 NB_WINDOW=3 bash $D/run-set.sh predict dynamics
NB_POLICY=adaptive NB_CAP=64 NB_RHO=0.9 NB_SOFT=1e-5 bash $D/run-set.sh adaptive-r09-cert dynamics
for p in "ra13-base:" "ra13-b64:NB_BUDGET=64" "ra13-extend32:NB_POLICY=extend NB_CAP=32"; do env ${p#*:} NB_CENSUS=1 bash $D/run-nb.sh nb-ra13 ${p%%:*} rebound-0.04-2; done
python3 $D/physcompare.py --json $D/summaries/physcompare-acc.json ref-acc policy-base ref-b64 extend32 stag64 ...
python3 $D/policytable.py policy-base ref-b64 ref-acc fail adaptive adaptive-r09 predict adaptive-r09-cert stag64 extend32 extend64
PERF_DIAGNOSTICS=off bash $D/run-nb.sh base cost-base pstruct-cost-5   # 成本：cost-base、cost-nbbase、cost-extend32、cost-stag64，见cost.py
python3 $D/cost.py --json $D/summaries/cost.json base nbbase extend32 stag64
for n in 4 8; do NB_BUDGET=64 NB_TOL=1e-9 bash $D/run-nb.sh nb ledger-h squeeze-b100w100-s$n; done   # 审查补测：h/2、h/4的参照，各约20至30s
python3 $D/ledgerstep.py --frames 80 policy-base/squeeze-b100w100 extend32/squeeze-b100w100 ref-b64/squeeze-b100w100 ref-acc/squeeze-b100w100 ledger-h/squeeze-b100w100-s4 ledger-h/squeeze-b100w100-s8
python3 $D/poolsim.py extend32 extend64 stag64; python3 $D/poolsim.py --cap 32 --refill 8 extend32
python3 $D/rn5sim.py extend32/squeeze-b100w100 extend32/rebound-0.04-2 extend32/pstruct-cost-3; python3 $D/exhausted.py extend32-worldtests extend64-worldtests
```

## 复现：FD5 100/100

`base`臂的`squeeze-b100w100`在第75帧失败（`frame=75 reason=seedTriangleInfeasible depth=3`），其76行记录与P3-A提交的`results-squeeze-b100w100.ndjson`逐值相同（`phase3-integration-acd-2026-09-24/dynamics/compare-results.py`，6942个值0不同）。普查（`fd5/squeeze-b100w100-policy-base.census.ndjson`，下表帧号为runner的1起帧号，一帧两个子步，h=1/240s）：

|段（段起点t0）|outer|逐outer修正（m）|接受步长|提交后最小三角面积比A/B|
|---|---|---|---|---|
|第74帧第1子步（0.60833s）|8，第8次收敛|7.0e-4、3.3e-4、1.6e-4、2.0e-6、6.8e-7、2.0e-7、1.9e-8、1.8e-10|0.52、0.11，其后整步|0.436/0.389|
|第74帧第2子步（0.61250s）|8，用尽|4.8e-3、3.6e-3、3.6e-3、3.6e-3、1.2e-3、1.1e-3、2.2e-4、6.6e-6|0.63、0.18、0.022、1、0.096、0.0053、1、1|0.439/0.391|
|第75帧第1子步（0.61667s）|8，用尽|0.24、0.24、0.027、0.013、0.26、0.13、0.054、0.017|0.048、0.0053、0.076、0.56、0.033、0.099、0.070、0.097|0.444/0.091|
|第75帧第2子步（0.62083s）|seed失败，拆到深度3|深度0：A的0号三角首根0.87；深度1至3：B的11号三角（起点面积比0.091）首根0.23、0.40、0.82，seed最大位移2.7、1.4、0.68mm|-|-|

（runner的第k帧覆盖[(k-1)/120, k/120]s；runner记录第74帧两个子步都用满8次，第75帧第一子步用满8次后提交、第二子步失败，与P3-A README一致。）

读法：

- 第74帧第2子步也是未收敛提交，留下6.6μm的误差，但它不是「再1到2次即收敛」：`ref-b64`与(e)从同一起点复算，前8次与基线逐位相同，之后q依次69.0、96.1、69.4、21.6、4.16、0.776，第14次才收敛，先升后降，是第2类「隆起」的例子。它说明第8次时的下降比率对还要多少次没有预测力，支持(e)、反对(b)(c)；它本身没有造成失败。
- 第75帧第1子步的精确Newton方向有0.24m之大，每步都被三角可行限步截短（`Kernel.feasiblePredictionScale`取首根的0.9倍），8步把B的11号三角从0.39压到0.091；能量每步下降，线搜索接受，接受检查（`World.acceptance`）只要求三角有向面积不低于参考的1e-10倍且时空路径不接触，与收敛无关，所以通过。
- 提交后速度v=(x1-x0)/h把这8个受限步的位移当作真实运动带进下一段：seed的惯性预测y在h/8时仍把11号三角推到翻转前82%处（最大位移0.68mm即约1.3m/s），拆分只缩短段长，不改已提交的速度，所以4层都失败（深度0的首个不可行三角是A的0号，深度1至3是B的11号）。这与P-STRUCT README「改数值：旋钮」一节对预算3失败的判读（未收敛误差经速度带进下一段的预测）是同一机制。
- 预算64（`fd5/squeeze-b100w100-ref-b64.census.ndjson`）：同一段从第14次outer起进入周期2的整步循环（修正15μm与7.9μm交替，q在4.4e4与2.6e4之间，数值来自滑移项，即某些摩擦帧在粘滞与滑动两支之间来回），64次不收敛，提交的点只差约15μm，run完成420帧、0交叉；(e)取32时同一段在第32次判失败，拆成两半后都收敛（深度1提交2段）。

## 普查

基线（`nb`臂无旋钮，逐位等于`base`臂）。动态32条（P3-A的FD1、FD2、FD4、FD5三种、FD6两种、FD7三种、回弹三种、七形状三态落地10s共12条，P-STRUCT的6个场景）：`summaries/census-base.md`；WorldTests按门：`summaries/census-worldtests-base.md`。列：提交段、island求解次数（只计提交段的最终分组）、用满8次（第8次收敛或未收敛）、其中未收敛照常提交、含未收敛岛的段、未收敛岛末次q的最小/中位/最大、其中末步被缩短（CCD、三角或线搜索）的个数、失败段（拆分之前每次失败计1）。

|场景|提交段|island求解|用满8次|未收敛提交|含未收敛岛的段|末次q最小/中位/最大|末步被缩短|失败段|
|---|---|---|---|---|---|---|---|---|
|carry-w60（FD1）|600|600|9|6|6|3.68/45.5/5.47e+03|0|0|
|press-b80（FD2）|480|541|15|8|8|1.43/12.4/101|0|0|
|push（FD4）|720|720|26|13|13|1.15/8.14/162|1|0|
|squeeze-b100w100（FD5）|149|168|6|2|2|66.4/3.16e+07/6.32e+07|1|4|
|squeeze-b80w60（FD5）|840|1367|34|18|18|1.49/18.7/7.62e+05|2|0|
|squeeze-hold0-b100w100（FD5）|600|1093|1|0|0|-|0|0|
|ear-b100w100（FD6）|780|1351|2|0|0|-|0|0|
|ear-throw-b100w100（FD6）|600|1126|2|2|2|1.4/5.65/9.9|0|0|
|stack-rest（FD7）|480|480|16|12|12|2.52/17.6/297|0|0|
|pyramid-rest（FD7）|480|480|23|10|10|10.7/115/121|0|0|
|wall-rest（FD7）|480|480|5|2|2|1.6/4.54/7.48|0|0|
|rebound-0.04-2（默认摩擦）|138|264|5|2|2|1.01/3.15/5.29|0|0|
|rebound-0.04-2-b0|138|264|4|2|2|1.05/1.19/1.32|0|0|
|rebound-0.04-8|552|1064|2|0|0|-|0|0|
|drop10七形状三态12条合计|28800|28800|320|196|196|1.02至1.02e+04（各条见`census-base.md`）|2|0|
|P-STRUCT 1只|480|480|1|1|1|8.15|0|0|
|P-STRUCT 2只|480|960|2|2|1|8.15|0|0|
|P-STRUCT 3只|480|940|25|18|17|3.15/7.4/81.2|0|0|
|P-STRUCT 5只|480|1129|163|113|104|1.02/7.49/1.82e+04|3|0|
|P-STRUCT两球相撞|138|264|4|2|2|1.05/1.19/1.32|0|0|
|P-STRUCT挤压|840|1188|97|80|80|1.63/38.1/2.12e+04|3|0|

合计动态43759次求解762次用满、489次未收敛（478段）；WorldTests 75个会步进的门28878段、34434次求解、257次用满、164次未收敛（30个门，最多的是W51 30次、GS11 23次、W49 18次）。P-STRUCT的6个场景在`479169a`上的数与P-STRUCT在`32e8405`上的记录逐项相同（它们无摩擦、无气体，集成的三条轨在这些场景里不改变路径）。

没有一个未收敛岛的末次q不大于1，即「最后一步已经在容差内、只是被限步或走的是预测方向」的情形在这些场景里没有出现，用尽预算的岛都是真未收敛。末步被缩短的只有12/489，多数未收敛岛最后几步是整步：原因在方向本身（活跃集跳升、隆起、线性尾部、循环），不在CCD限步。

## 候选实测

每个策略都在同样的32条动态与101个门上运行（`summaries/census-<label>.jsonl`）。对照用两个参照：预算64（`ref-b64`，其余不变）与更准确解（`ref-acc`，容差1e-9m、预算64）。`summaries/policy-table.md`（「偏差」为每条run逐帧质心到`ref-acc`的最大距离，取32条的中位；「超过基线2倍」数run；outer合计含失败段，基线的FD5只有75帧，所以比值略偏大）：

|策略|未完成run|未收敛提交的岛|失败段（拆分）|超过8次后收敛的岛|单岛最多outer|单帧最多outer（run）|outer合计/基线|对ref-acc偏差中位（m）|偏差超过基线2倍的run|回弹e|
|---|---|---|---|---|---|---|---|---|---|---|
|基线（预算8，照常提交）|1|489|4|0|8|38（5只）|1.000|5.36e-05|0|0.13486|
|参照：预算64|0|1|1|496|64|76（FD5）|1.037|1.77e-06|0|0.13486|
|参照：1e-9m、预算64|0|1|5|829|64|83（5只）|1.301|-|0|-|
|(a)用尽即拆分|13|0|358|0|8|111（挤压）|0.676|6.28e-05|17|0.13731|
|(b)几何比ρ=0.7，上限64|1|0|207|314|23|114（5只）|1.030|1.45e-05|5|0.13486|
|(b)几何比ρ=0.9，上限64|0|0|192|322|23|102（5只）|1.052|1.02e-05|3|0.13486|
|(c)速率预测，w=3，上限64|2|0|140|361|23|79（FD5 80/60）|1.015|9.83e-06|2|0.13486|
|(d)(b)ρ=0.9加减量证书δ=1e-5m|0|207（证书放行）|120|160|12|99（5只）|1.040|3.06e-05|2|0.13486|
|(f)停滞判据w=8，上限64|0|0|5|499|23|68（FD5 80/60）|1.037|1.77e-06|1|0.13486|
|(e)延长到32|0|0|2|496|32|65（5只）|1.037|1.77e-06|1|0.13486|
|(e)延长到64|0|0|2|496|64|91（FD5）|1.037|1.77e-06|1|0.13486|

（(e)与(f)「超过基线2倍」的1条是FD5 100/100：基线只跑到第75帧，偏差只在75帧上算；`ref-acc`在FD5里自己也拆了一次。）

- (a)失败的13条中，9条在第1帧（P-STRUCT 4个堆放场景、FD4、FD7贴墙、treble max、heart max、bunny max落地），其余在FD5 80/60第74帧与三条落地的第646到767帧；原因是与h无关的隆起或在h/8仍不够快的线性尾部，拆分不能消除（例：P-STRUCT 1只第2段在h到h/8的q序列几乎相同，4、8、14、19、19、14、8；heart max首段的比率在h为0.67、h/8为0.52，8次都不够）；P-STRUCT 1只在基线下随后一段就收敛（115、1.18、0.13）。(a)在数据里停轨，在产品里会频繁走到第3节F2冻结，不可用。另外拆分本身改变局部h，隐式Euler的数值耗散随h变化：回弹在(a)下拆了几段，e由0.13486变为0.13731（1.8%）。
- (b)与(c)的问题是q不单调：活跃集跳升（如5.46、117）与隆起使「第8次时是否按几何比下降」对最终能否收敛没有预测力。离线按`ref-b64`的逐outer历史模拟（同一迭代序列在停止点之前与各策略相同）：497个超过8次的求解中，几何比0.7与0.9的判据分别把219与204个拆掉，而其中496个在64次内会收敛；无条件延长到16、24、32分别拆掉10、4、1个。
- (d)在这些场景里几乎总在第9次放行（单岛最多12），数值上是「基线加一次」，与基线同样提交未收敛点，偏差中位3.06e-5m，不满足本任务「不再提交用尽预算的未收敛点」的前提，不推荐；减量本身作为诊断有用（第2节）。
- (e)与(f)：32条全部完成、0个未收敛提交，偏差中位与预算64参照相同（1.77e-6m），回弹e=0.13486；(e)取32除FD5那一段外与预算64逐值相同。(f)多拆3段（bunny max、两个挤压：隆起在第16到18次被停滞判据误判），在FD5循环上省14次outer，单帧最坏outer没有降低（68对65）。

### FD5 100/100与D13

|策略|FD5 100/100|释放后0.042s最小间隙/结束|交叉|对ref-b64质心偏差|回弹e（默认摩擦）|RA13（关预测）回弹e/残差占KE0|
|---|---|---|---|---|---|---|
|基线|第75帧失败|-|0|-|0.13486|0.29010/+0.768|
|预算64|完成（1段64次未收敛提交）|0.344m/0.101m|0|0|0.13486|0.13486/-0.357|
|(e)延长到32|完成（1段拆分）|0.342m/0.132m|0|2.4e-2m（拆分后的另一条轨迹）|0.13486|0.13969/-0.318|
|(f)停滞，上限64|完成（1段拆分）|0.342m/0.132m|0|2.4e-2m|0.13486|0.14041/-0.315|

FD5规定协议下两球在松手前已互相滚开（P3-A「与设计的出入」第11条），「不粘」在这里只检验没有别的机制粘住；hold 0变体（`squeeze-hold0-b100w100`）在基线下不用尽预算，各策略与基线逐值相同。RA13那一列说明：去掉滑移状态预测后，基线的碰撞段连续未收敛，账本出现0.768倍KE0的未计入增益；(e)在同样的Newton方向下不提交未收敛点，残差为负（-0.318倍KE0，为数值耗散），e与预算64相差3.6%，差别来自两次拆分改变了局部h。

### 成本

`summaries/cost.log`：P-STRUCT场景用portable后端、`PERF_DIAGNOSTICS=off`、无普查，按进程退休指令计（与负载无关）；P3-A的run只有进程CPU（与另一条轨并发，1分钟负载4到10，只作参考）。`nbbase`是`nb`臂无旋钮（计算q的开销，对`base`为1.000到1.002倍）。

|场景|基线指令合计（亿）|(e)/基线|(f)/基线|每帧最坏指令（亿）基线/(e)|每帧最坏outer基线/(e)|
|---|---|---|---|---|---|
|1只|175|1.002|1.002|1.61/1.94|9/12|
|2只|370|1.002|1.003|3.15/3.83|18/24|
|3只|847|1.022|1.022|11.2/14.3|29/35|
|5只|2616|1.071|1.070|23.2/32.5|38/65|
|两球相撞|118|1.006|1.006|6.22/6.50|16/16|
|挤压|1105|1.116|1.117|9.69/17.0|16/36|

P3-A的run（CPU，只作参考）：落地round deflated合计0.998倍、每帧最坏11.1到14.5ms；FD2 1.003倍；回弹0.998倍；FD5 80/60合计1.032倍，每帧最坏61.9到165.8ms；FD5 100/100基线在第75帧失败，(e)每帧最坏180ms。

### WorldTests

`summaries/gatecompare.log`（「触发」指该门的基线普查里有未收敛提交的岛）：

|策略|PASS/101|不触发的71个门|触发的30个门中输出不变/改变但仍过/变红|
|---|---|---|---|
|(a)|83|71个逐行相同|0/12/18|
|(b)ρ=0.9|94|71个逐行相同|2/21/7|
|(f)|97|71个逐行相同|3/23/4（W1、W50、GS11、W66）|
|(e)取32|97|71个逐行相同|3/23/4（W1、W50、GS11、W66）|
|(e)取64|98|71个逐行相同|4/24/3（W1、W50、GS11）|

(e)的4个红门的原因：W1比较World与独立Kernel的单体步，Kernel的全局步自有写死的预算8（`Kernel.swift`第2082行），World延长到22次收敛后二者不同；W50是对旧提交`1098087`的逐位哈希，场景里有用尽预算的段；GS11要求「结口事件run不拆分」，其中一段按0.955的比率线性收敛，32与64次都不够，拆分后收敛；W66（i）要求一段不拆分，该段在h下按0.72收敛，需要约46次，取64时通过。设计文档第5节给出这些门的改写。

## 审查补测

- **统一账本逐帧增量**（`summaries/ledgerstep.log`）。P3-A runner的`energyResidualJ`是累计值。FD5 100/100前80帧，(e)取32、取64与(f)都有8帧为正增量（第62至72帧），最大1.91e-5J（第68帧，此时储能0.105J）；容差1e-9m、预算64的参照在这些帧上逐帧相同，所以它们与收敛容差和预算无关，这几帧`externalWorkJ`、`handWorkJ`、`frictionInputWorkJ`都为0。全程(e)有24帧为正，最大1.99e-5J（第100帧）。同一参照在每runner帧4、8个子步（h/2、h/4）下，第62至73帧正增量之和1.08e-4、5.5e-5、2.8e-5J，第88至107帧2.1e-4、1.1e-4、5.8e-5J，最大单帧1.96e-5、1.06e-5、7.7e-6J：一阶地随h变小，是时间离散的效应，不是漏记某一项功。未收敛提交造成的跳升大得多：基线第75帧+1.86e-2J，预算64与容差1e-9m参照在第75帧提交循环点+1.3e-3J，RA13回弹基线第4、5、7帧超过1e-4J（最大+4.0e-3J），(e)的回弹最大4e-18J。设计的NB5据此改为累计残差≤0且逐帧正增量≤1e-4J。
- **每球延长需求与额度**（`summaries/poolsim.log`）。把(e)取32普查里每次岛求解（含失败段、拆分片、合并前的求解）超过8次的部分记到岛内每只球，每球每个产品帧（1/60s，4个子步）最大需求：FD5 80/60 49次（第37帧，子步23、17、9、0），P-STRUCT挤压33次，FD5 100/100 32次，5只20次，其余≤15次。原稿的「每帧32次、每帧重置」在FD5 80/60与P-STRUCT挤压各有2个（球，帧）超出；容量64、每子步补16次的额度在32条动态上没有一次求解超出（最低余33），容量32、每子步补8次时FD5 80/60有1次超出。
- **RN5重放**（`summaries/rn5sim.log`）。「只计最后一个岛」的`extendedOuterIterations`在FD5 100/100（8个有延长的段）与回弹（2段）上与正确值逐段相同；P-STRUCT 2只、3只、5只与FD2 press-b80分别有1、5、21、2段不同，P-STRUCT 3只的第2个子步（三个岛11、11、1次）正确值6、RN5给0。
- **用尽上限的清单**（`summaries/exhausted.log`）。WorldTests在C=32下16次：W23 1次与W51 6次（h=1/960s的深度2，33次收敛，第32次q=1.03，拆到深度3），W66两个run各3次（h、h/2、h/4都用尽，深度3收敛），GS11、GS13、W67各1次（C=64下仍用尽，拆一次收敛）；C=64下只剩后3次。动态在C=32与64下都只有FD5 100/100那一次。

## 限制

- 只有这32条动态与101个门；窗口resize、多扇窗口、notes与donut带摩擦、气体动态、P3-B手的动态没有跑。portable后端只用于P-STRUCT的6个场景，WorldTests与P3-A的run只跑了Accelerate。
- 成本只在同机并发下测得；指令数可靠，CPU只作参考。
- 线性尾部与隆起的原因只有旁证：shared-cavity面积项在`Kernel.makeGlobalEnergySystem`里只取Gauss-Newton部分（(1/c)∇A∇Aᵀ，丢掉(1/c)(A-A_goal)∇²A），形状项也以权重乘梯度外积成行，这类近似会给出线性收敛且h越小越快，与观测一致，但本批没有改Hessian去检验。
- 离线模拟（第「候选实测」节第2条）只在各run第一次偏离之前与真实策略相同，之后状态不同，只作判据的比较。
