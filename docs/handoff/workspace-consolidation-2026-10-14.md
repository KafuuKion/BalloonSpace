# 2026-10-14项目资料与文档整合交接

本轮是项目内文档、目录用途与恢复入口核对。现行需求见[confirmed-current](../requirements/confirmed-current.md)，工作约束见[constraints](../requirements/constraints.md)，完整长期输入需求见[input-interaction](../requirements/input-interaction-long-term-2026-10-14.md)。`PROJECT_STATUS.md`与`PROJECT_MAP.md`改为紧凑的当前入口，原完整内容分别保全为历史归档；原始Word/机械转换需求没有改写。存储迁移的精确结果由本次协调者的资料回执继续记录，目录规则以[PROJECT_LAYOUT](../../PROJECT_LAYOUT.md)为准。

状态与地图原文已分别逐字节保全至`data/archives/project-status-through-20261013.md`（SHA256`770e1475b6f03663cade1362eeb8bc69752b151e889b389feb5d5d365c2c3ba5`）与`data/archives/project-map-through-20261013.md`（SHA256`5b2c3673e0b1cae404a068b7b008cffa7ac98b0003acffa7ef1543528e625f1b`）。原根文档中的相对链接仍以项目根为原始base；为保留字节没有改写归档链接，当前可点击导航用根`PROJECT_MAP`/`PROJECT_STATUS`。旧地图中的模块/工具职责完整保留在归档，根地图重新列出现有七个源码目录和正式资源的职责。

本任务2026-10-14最新用户补充：「还有其他项目和事项在本机并行，因此剩余空间波动是符合预期的」（当前消息未提供Sentinel ID）。本轮回收量按自有逐文件处置及验证记录计算，不能由全机可用空间差额推断；写入前保留10GiB检查，不读取或打断无关项目。文档整合与活动cloud修复继续并行。

## 当前状态依据

产品/source整合基线commit为`60999dd899895ab5674b3ca09ff5ef4f73304ab4`（本轮开始时HEAD），C1组合source为`ed2766cfe64843d11a85f8fa9a7b0f0d56d2a733ab9390a5d7bc1120fee40b18`。[提交回执](../../data/exports/quota-window-20261013/c1-composed-native/integration/INTEGRATION-VERIFICATION.json)确认457项非生成source pins、生成身份及14个提交路径；[native结果](../../data/exports/quota-window-20261013/c1-composed-native/RESULTS.md)记录35 gas、11 floor/cold、52 XCTest和softness100/default50各1920 World/GPU/video。native报告写于提交前的「未应用」不再代表当前Git状态；没有激活、用户存储打开/迁移或七family发布验收。后续显式路径文档/存储提交会推进Git HEAD；它不是新的Sources/Tests集成或物理验收，不推导新的ed2766组合身份。

cloud恢复快照r67时间`2026-10-14T05:55:51.817545+00:00`，HANDOFF/JSON与输入bundle按协调者提供精确Drive对象下载并核对SHA。保全路径在[data/cloud](../../data/investigations/storage-consolidation-20261014/cloud/)；正文的`FROZEN_FOR_PUBLICATION`/待回读标记仍为源快照原文，不能修改成此次接收回执。554个归档catalog记录未批量下载/解压/逐条审阅。当前实验状态与本机已集成源码是两种事实。

父任务在2026-10-14转交较新[Notes进展增量](../../data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json)：runtime default-off refresh真实1920步gas循环通过；用户明确接受frame1494视觉可忽略的单次颈邻跳动，该单点不列当前视觉阻塞。完整严重交互回归仍待完成。本轮没有获得精确source/profile/receipt、asset/视频pin或用户消息ID，故记为父任务转交进展，不当作独立验证凭证，也不宣称本机已集成/激活或完整发布。冻结r67原件及旧失败保持不变。

| 当前主题 | 已知证据 | 尚未完成/不外推的边界 |
|---|---|---|
| Gas/cold/C1五family | 本机60999dd、精确ed2766 native限定门已通过。 | 正式激活、迁移、可见完整产品/七family验收未发生。 |
| Notes runtime/严重交互 | 较新父任务进展：default-off runtime refresh真实1920步gas循环通过，用户接受frame1494视觉可忽略的单次颈邻跳动。 | 完整严重交互回归pending；精确source/profile/receipt/用户消息ID缺失，未据此认定本机整合。r67旧27ad76释放负面及3944 inner抵消仍为历史原夹具事实。 |
| Treble几何准入 | whole-stage observer405 capsule匹配492接受帧并复现493拒绝，3361归档成员已保全。 | 无live solver修复/完整cycle PASS；121至123 transient非阻塞裁决不等于整个Treble接受。 |
| Donut表示/owner | StageB真实owner identity publication off/on首帧门通过，offline1559 transport parity；Mac静态probe纠正有独立限定证据。 | 完整mesh/动态cycle/App/GPU材质验收未完成。 |
| SVG/曲线/绳 | r67保存固定路径SVG R3、library-only曲线与default-off rope R6各自源码和独立检查。 | 未形成最终组合，需统一identity/provider及Localization合并；绳dt/大扫掠仍有限制，曲线真实Sheet/面板未验。 |
| 长期输入 | 两项完整原文、验收矩阵、压力物理上限纠正、SDK编译限定调查已落档。 | 原始局部点语义/整体固定范围、系统基准读取fallback、首次启用、硬件标定与实际实现待验。 |
| 材料/液体/透明度研究 | 纯材料尾部、静态液体neck力矩、opacity sidecar有限定实验记录。 | 非live blocker修复/湿态World准入/运行渲染或用户视觉通过；不改变当前发布主线。 |

## 来源与核对范围

- 已读入口：`CLAUDE.md`、`PROJECT_LAYOUT.md`、`PROJECT_MAP.md`与`PROJECT_STATUS.md`最新段/相关历史段，开发指引§1至3及相关编号决策；需求v1全文与Q1至83相关条目；2026-09-19 release priorities、2026-09-30 release-scope/2.1/longterm、2026-10-01 expanded backlog及相关兼容/恢复/input条目；本机gas/cold/C1结果与C1提交回执。
- cloud已读：r67 HANDOFF全文、RECOVERY顶层/current_state/明确supersession和恢复提示；输入bundle两成员全文。catalog历史字段仅检索与当前冲突相关内容，其余未作逐条内容审阅。
- 较新状态补充：2026-10-14父任务转交Notes runtime1920循环和frame1494单点视觉接受；原转交文本、来源类型和缺失身份字段单独留在`data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json`证据中，未收到精确执行/视频资料。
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
9. 较新父任务增量把Notes runtime default-off refresh1920步gas循环记为通过，并报告用户接受frame1494单次颈邻跳动；该单点不再列视觉阻塞。缺少exact source/profile/receipt/用户消息ID，完整严重交互仍pending，保留这种来源缺口而非继续沿用r67作最终当前状态。

