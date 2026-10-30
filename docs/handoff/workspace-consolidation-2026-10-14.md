# 2026-10-14项目资料与文档整合交接

> 当前状态补充：本文早期存储章节仅作迁移阶段 provenance。后续精确回执覆盖其删除/冻结状态：已按授权删除经核验的 `__deprecated` 批次；临时5GiB余量是本日指定释放阶段的底线，一般后续操作回到10GiB。原生Git packing已完成并解除阶段冻结；仅剩GitAI六个capture仍处于当前owner的阶段性freeze。不要将本报告首页或存储整合README中的旧阶段文字当作当前总验收。最终检查与本次三份文档修复见[独立当前文档检查报告](../../data/investigations/storage-consolidation-20261014/report/current-docs-final-check/README.md)。

本轮是项目内文档、目录用途与恢复入口核对。现行需求见[confirmed-current](../requirements/confirmed-current.md)，工作约束见[constraints](../requirements/constraints.md)，完整长期输入需求见[input-interaction](../requirements/input-interaction-long-term-2026-10-14.md)。`PROJECT_STATUS.md`与`PROJECT_MAP.md`改为紧凑的当前入口，原完整内容分别保全为历史归档；原始Word/机械转换需求没有改写。存储迁移的精确结果由本次协调者的资料回执继续记录，目录规则以[PROJECT_LAYOUT](../../PROJECT_LAYOUT.md)为准。

状态与地图原文已分别逐字节保全至`data/archives/project-status-through-20261013.md`（SHA256`770e1475b6f03663cade1362eeb8bc69752b151e889b389feb5d5d365c2c3ba5`）与`data/archives/project-map-through-20261013.md`（SHA256`5b2c3673e0b1cae404a068b7b008cffa7ac98b0003acffa7ef1543528e625f1b`）。原根文档中的相对链接仍以项目根为原始base；为保留字节没有改写归档链接，当前可点击导航用根`PROJECT_MAP`/`PROJECT_STATUS`。旧地图中的模块/工具职责完整保留在归档，根地图重新列出现有七个源码目录和正式资源的职责。

本任务2026-10-14最新用户补充：「还有其他项目和事项在本机并行，因此剩余空间波动是符合预期的」（当前消息未提供Sentinel ID）。本轮回收量按自有逐文件处置及验证记录计算，不能由全机可用空间差额推断。此句记录最初阶段的10GiB检查；后续用户为指定空间释放阶段批准临时5GiB底线，一般未来任务恢复10GiB，不读取或打断无关项目。文档整合与活动cloud修复继续并行。

## 当前状态依据

产品/source整合基线commit为`60999dd899895ab5674b3ca09ff5ef4f73304ab4`（本轮开始时HEAD），C1组合source为`ed2766cfe64843d11a85f8fa9a7b0f0d56d2a733ab9390a5d7bc1120fee40b18`。[提交回执](../../data/exports/quota-window-20261013/c1-composed-native/integration/INTEGRATION-VERIFICATION.json)确认457项非生成source pins、生成身份及14个提交路径；[native结果](../../data/exports/quota-window-20261013/c1-composed-native/RESULTS.md)记录35 gas、11 floor/cold、52 XCTest和softness100/default50各1920 World/GPU/video。native报告写于提交前的「未应用」不再代表当前Git状态；没有激活、用户存储打开/迁移或七family发布验收。后续显式路径文档/存储提交会推进Git HEAD；它不是新的Sources/Tests集成或物理验收，不推导新的ed2766组合身份。

cloud恢复快照r67时间`2026-10-14T05:55:51.817545+00:00`，HANDOFF/JSON与输入bundle按协调者提供精确Drive对象下载并核对SHA。保全路径在[data/cloud](../../data/investigations/storage-consolidation-20261014/cloud/)；正文的`FROZEN_FOR_PUBLICATION`/待回读标记仍为源快照原文，不能修改成此次接收回执。554个归档catalog记录未批量下载/解压/逐条审阅。当前实验状态与本机已集成源码是两种事实。

父任务及[小型alignment packet](../../data/investigations/storage-consolidation-20261014/cloud/alignment-patch-20261014/README.md)提供精确后继`d754fff3e477a14adf2faa6b41cee3e706e0b574c11e28d782cc8e2f271c65f6`：[现行增量记录](../../data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json)。1920 freecycle与1920出生/挤压/保持/释放组合严重回归均完成并独立审计，出生前一直启用，678 contact安装/480全部held/零pair/component构造；late-held非刚性max0.126208mm，释放前40步max0.639115mm，240Hz单步的1462至1472方向余弦均值+0.961366。仍有明显步内循环。default-off是发布设置，不能写为本次「default-off测试通过」；交互性能、最终App策略/整合、通用family及本机合入未验，不是整体发布接受。

较新父任务转达用户`Sentinel_fee91c69f3b081919e82781b30b102af`原文：「如果在donut已结束时，notes和treble均仍然无法找到可用的解决方案，则可以转为非阻塞项，在当前版本中不包含notes和treble，后续再解决。donut仍然是阻塞项。」在Donut完成时且两者均无可用方案，才可选择同时延后；当前修复继续，无即时源码/资产/UI移除。父任务早期报告Notes无测试hook的cloud Release Core严重held约766ms/物理步，远超240Hz的约4.167ms/步预算；这是cloud初报，不是本机测量。之后本机独立计时已完成：baseline `13730934` / candidate `fcfccd11` 各1000步，同机精确parity通过、零不匹配；candidate settle/compress/held均值17.214/30.872/97.150ms/子步，仍分别为预算4.13/7.41/23.32倍。native与cloud比较仍从step400开始差异、每次2322字段不匹配，原因未定位。本机结果是headless Core，不是Mac FPS，也不代表完整发布性能接受；[精确结果](../../data/investigations/notes-core-native-20261014/RESULTS.md)及[任务关闭回执](../../data/investigations/notes-core-native-20261014/COMPLETED.json)记录身份和边界。

freecycle归档Drive`133jTO5xzc6956l3IaXmSZqiGJdFfnqvC`，3,216,704B，SHA256`c5ff8d3be725acea94b9e441b83b4b39aed41325285d1cdbbdbfcfdd3d8e6e59`；严重回归归档Drive`1ZnEsXUUcq11ouxRFO9PaLHnSSUKq0sMw`，31,270,980B，SHA256`1b327a2b3d1fa532cfea9df3ede40181b0a3b0bb9de6e65f4a6fc53bde94deff`，父任务报告新鲜回读2031 payloads核验。本文owner只核对小型alignment来源，未下载大型证据或重跑。前驱moving-refresh视频1494颈邻单点获`Sentinel_6a1060a900408191959878f68d80e90e`认可，右侧改善获`Sentinel_1d672c0eebc48191be1c53441a67e24b`确认；新候选1494约1.85472mm近似前驱但不逐位相同/未另获目检，视觉批准保留原事件范围。

| 当前主题 | 已知证据 | 尚未完成/不外推的边界 |
|---|---|---|
| Gas/cold/C1五family | 本机60999dd、精确ed2766 native限定门已通过。 | 正式激活、迁移、可见完整产品/七family验收未发生。 |
| Notes runtime/严重交互 | d754fff3在出生前持续启用，freecycle1920和组合严重1920均通过/独立审计；非刚性late-held0.126208mm、释放前40步0.639115mm。同机baseline `13730934` / candidate `fcfccd11` 精确Core各跑1000步，完整轨迹parity 1000/1000、零不匹配；candidate held均值97.150ms/子步。 | 发布默认关闭与测试启用分开；仍有步内循环，held均值仍约为4.167ms预算23.32倍。native/cloud step400起仍差异；原因未定位。可用性能/最终App/通用family/源码整合未验。前驱1494单点认可不等于新候选完整视觉接受。 |
| Treble几何准入 | 较新edge-projection候选再次出现交叉，仍开；r67 observer/493拒绝保留历史。 | 没有完整cycle/App验收；121至123 transient非阻塞裁决不接受整个Treble。 |
| Donut表示/owner | actual omitted-slot case119通过，ring38在489仍拒绝；旧StageB首帧/parity保留原scope。 | 完整孔洞动态/App/GPU材质仍未验收，不把單case通过扩张。 |
| SVG/曲线/绳 | r67保存固定路径SVG R3、library-only曲线与default-off rope R6各自源码和独立检查。 | 未形成最终组合，需统一identity/provider及Localization合并；绳dt/大扫掠仍有限制，曲线真实Sheet/面板未验。 |
| 长期输入 | 两项完整原文、验收矩阵、压力物理上限纠正、SDK编译限定调查已落档。 | 原始局部点语义/整体固定范围、系统基准读取fallback、首次启用、硬件标定与实际实现待验。 |
| 材料/液体/透明度研究 | 纯材料尾部、静态液体neck力矩、opacity sidecar有限定实验记录。 | 非live blocker修复/湿态World准入/运行渲染或用户视觉通过；不改变当前发布主线。 |

## 颈柔软度、原生接续与维护授权

October11助手建议`Sentinel_35c30b3ce2248191af9b0e7ba1659cd6`的第一种含义是：颈部柔软度越大，越容易被气体压强和水重量等真实负载撑开并形变。用户`Sentinel_dca71d7623648191b514b23c0df28245`明确答复「是的，采用前一种含义。历史Q71不是我的预期做法，可作废」。旧Q71原正文/补充及Q72依赖旧方向的解释加历史标注保留；出生默认/覆盖/存档及固定标准/MAX规则不自动重新确认，新物理映射/UI/保存适用性待验。用户`Sentinel_ff1502b36f8c8191948188878431bebb`允许提出历史冲突，且部分旧记录未确认，不代表所有旧需求一并作废。本轮无物理/代码变更。

原生权威主checkout为`~/Documents/Dev/BalloonSpace`，主SwiftPM scratch为`data/build-cache/swiftpm/main/`。[worktree精确映射](../../data/investigations/storage-consolidation-20261014/git/worktree-relocation-map.json)列出分支/目标；执行状态仍按relocation journal。实验App编译须选择自己的明确branch/source/profile，不能假设60999dd历史产品基线或任意最新目录就是d754fff3。本次2026-10-14文档writer未stage/commit或写Git；父任务已报告原生Git守恒维护完成并解除本轮冻结；[完成回执](../../data/investigations/storage-consolidation-20261014/git-maintenance/object-conservation-after.json)记录对象/refs/index/admin守恒及前后fsck通过，无活动整合迁移锁。后续冻结按owner当前精确阶段状态及最新root release receipts执行；不得以本报告早期阶段文字推断永久禁令或解除尚存阶段freeze。September14历史空`maintenance.lock`未在本轮操作，它不是本轮建立的迁移锁。

[当前本地用户原文](../../data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json)为「如果已确认仍有价值的数据不会被不可逆破坏，且动作可追溯，那我批准你直接进行Git/GitAI 的历史对象整理」。完全保全且可追溯的项目维护已获批准，不再笼统待批；有用数据/历史丢失、全面expiry/rewrite和无关项目/全局服务动作仍在范围外。原生Git保全阶段已由owner完成并解除；剩余六个GitAI capture仍有单独的阶段性freeze。本文件不建立新锁，GitAI阶段状态按owner最新精确回执处理。

新增发布范围/初步性能裁决后再次运行`python3 scripts/dev/storage_check.py`：[当前只读回执](../../data/investigations/storage-consolidation-20261014/docs/storage-check-after-release-scope-20261014.json)为`ok=true`、0 findings，135个当前入口链接通过，根`.build*`/孤立输出均空，缓存元数据15,064项扫描完整。观察可用空间28.28GiB，仅为该时点快照，不作为本轮回收量；[前次回执](../../data/investigations/storage-consolidation-20261014/docs/storage-check-after-neck-severe-reconciliation-20261014.json)保留。脚本用`/usr/bin/git`及`GIT_OPTIONAL_LOCKS=0`读取暂存信息，不stage/commit或维护Git。

## 来源与核对范围

- 已读入口：`CLAUDE.md`、`PROJECT_LAYOUT.md`、`PROJECT_MAP.md`与`PROJECT_STATUS.md`最新段/相关历史段，开发指引§1至3及相关编号决策；需求v1全文与Q1至83相关条目；2026-09-19 release priorities、2026-09-30 release-scope/2.1/longterm、2026-10-01 expanded backlog及相关兼容/恢复/input条目；本机gas/cold/C1结果与C1提交回执。
- cloud已读：r67 HANDOFF全文、RECOVERY顶层/current_state/明确supersession和恢复提示；输入bundle两成员全文。catalog历史字段仅检索与当前冲突相关内容，其余未作逐条内容审阅。
- 发布范围/初步性能新补充：父任务转达上述精确用户Sentinel与原文，并报告无hook cloud Release Core严重held约766ms/步；这是当时cloud初报。之后本机测量已完成并由本页上文的独立RESULTS/COMPLETED回执支持；same-native逐字parity通过，native/cloud差异从step400起仍待定位。本轮不重跑。此前`f99cdf62a71ba7ca015d41b9bf505df111a84df349ff688af54bb47611f2363e`文档清单已通过独立复核；原清单及核对回执保全，新增范围单独重新核验。
- 较新状态补充：父任务及精确小型alignment包提供d754fff3身份、完整严重1920回归、独立审计/归档pin、前驱视频认可ID和Q71纠正；原先gas-only/pending描述留在增量JSON历史字段。本轮未重验大型物理/视频证据。
- [document-inventory-before](../../data/investigations/storage-consolidation-20261014/docs/document-inventory-before.json)记录127件整理前文档的路径、大小与SHA，仅为库存；[consulted-sources](../../data/investigations/storage-consolidation-20261014/docs/consulted-sources.json)标记实际阅读范围及选定来源SHA。
- [evidence-matrix](../../data/investigations/storage-consolidation-20261014/docs/evidence-matrix.json)映射现行结论、状态、来源selector与限制；[conflicts](../../data/investigations/storage-consolidation-20261014/docs/conflicts.json)保留新旧冲突、覆盖理由及未定项；[verification](../../data/investigations/storage-consolidation-20261014/docs/verification.json)记录文档结构/链接与原文保全核对。
- 原输入md从精确r3-native-SDK bundle复制到正常需求目录，正文逐字节保持；原bundle、本机提取来源与backlog仍保留。原文标题自称r1不改写成r3，r3是承载包修订名。

## 不能静默消除的冲突

1. 原开发指引§1.3曾指向不存在的`BalloonSpace-requirements-v1.md`，真实原文为`BalloonBoard-requirements-v1.md`；本轮对应文件owner已修正live指引并增加现行需求入口，原错误留在整理前来源记录。
2. 旧文档头Q36/Q37待确认与历史「当前还不开始开发」、build20/22、旧C1 inactive、cold floor失败等是不同时间点。本机cold a19cb79、C1 60999dd与r67覆盖已解决源码/验收状态；不把旧缺陷重开，也不抹除旧失败。
3. C1结果报告曾建议核验460叶，正式提交回执为457个source pins加生成身份；本轮按正式字段区分计数，不凭总数推导缺文件。exact-input/pre-repair失败原样保留。
4. 原需求macOS26/Q33目标与当前macOS14 build target存在支持口径差异；后者只证明编译target和限定native环境，不宣称所有macOS14设备功能支持。最终最低支持/完整显示矩阵尚待明确。
5. pressure安全上限原先可误读为应用输出，经最新用户纠正首先指实际施加于触摸板的力；物理默认值、归一化与物理单位映射均未定。限定SDK查找未发现getter不等于穷尽所有公开接口。
6. 输入backlog的priorityConstraint仍写「blocking Treble」，与r67最新Treble121至123 transient降非阻塞不同；它仅是长期任务不得抢当前修复容量的旧摘要，不改变当前具体门分类。
7. 旧Q42缩孔撤销与后续Q55/2.x适度缩孔并存，按版本/具体裁决解释，孔拓扑/合法性持续有效；不静默把全部缩孔历史当一条永久统一门。
8. r67 `current_restore_guidance`仍保留「3944 improved」「1440 is not a pass」等前代说明，而该快照中27ad76 stationary1440有接受证据；两者source/观察量不同。仅在冻结r67内部，原27ad76 release1920负面和inner-cancellation纠正优先于该快照旧恢复提示，不适用于较新父任务增量，也不能合并成全面通过或全面失败。
9. 先前父任务增量的「仅gas通过/严重pending」已由精确d754fff3出生前启用的1920组合严重通过覆盖；发布default-off不能误写为测试关闭。归档身份/认可ID已补齐，但当前writer未重验大型证据，最终App/交互性能及本机整合仍未验；前驱单点认可不转为新候选全部视觉接受。
10. Q71仅改时序/标准与MAX不变及旧柔软度方向已被明确作废；原文保存历史，R14改为气压和水重下的真实易形变含义。旧出生默认/覆盖存档仅为实现事实，新映射分别验收；不推导其它历史要求全作废。
11. 项目Git/GitAI完全保全且可追溯的历史对象整理已有本地用户条件批准；当前文档owner的refs/index冻结是任务分工约束，不是维护本身仍缺用户许可。损失有用历史等仍需另行授权。
12. 最新用户许可只在Donut完成且Notes与Treble两者均仍无可用方案时，才可选择同时从本版延后；不是立即或逐个自动降级，也不允许跳过Donut。先前目标七family验收事实保留，实际发版范围尚未选择。
13. Notes限定形状/稳定性PASS和可用发布性能是不同门。约766ms/步是父任务早期的无hook cloud Release Core held初报；后续本机精确Core候选held均值为97.150ms/子步、same-native千步轨迹parity通过，但仍超预算且不含App渲染。native/cloud step400起的差异未定位；没有Mac FPS或完整性能验收结论。

## r75文档overlay与本机同步边界

后续cloud central-document revision r75（695 records）及 cloud-docs-r1 的 source/version pins 已放入[document-sources](../requirements/document-sources.json)。本次采用语义合并到现有native中央文档，保留native长版问答、storage layout与输入补充；原13文档handoff仍按原manifest只读导入，cloud r1原包与r75本身均不覆盖。r67原始材料继续标为当时快照，不冒充r75。

Cloud r1的 25 个 requirement groups 与native长期输入正文均已校对；输入补充哈希保持完全相同。后续owner更新为：Donut permitted-v2的111 arithmetic、548 exact-sign、2,388 fixture queries、五视图688,030 samples通过，7个coverage discrepancies仍开且App Gate B未跑；Treble trajectory以490 accepted frames后于World494 clean-entry domain refusal结束，commits 484–490 proof/ledger保留但target residual达15.36%，候选拒绝promotion。四个held uploads与七个managed worktrees继续未解决，Donut parent reservation不释放。本合并不改变产品源码、现行优先级或发布门，也不把cloud-relative filesystem路径写成Mac命令。
