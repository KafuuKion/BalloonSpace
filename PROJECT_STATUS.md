# BalloonSpace当前状态

核对日期：2026-10-14。本页是当前接手入口。完整旧状态逐字节保全在[2026-10-13及以前的状态 历史记录](data/archives/project-status-through-20261013.md)，旧段中的「当前」、build号、分工与门禁只代表记录时点。现行需求见[confirmed-current](docs/requirements/confirmed-current.md)，执行约束见[constraints](docs/requirements/constraints.md)，目录职责见[PROJECT_LAYOUT](PROJECT_LAYOUT.md)，逐项来源与冲突见[整合交接](docs/handoff/workspace-consolidation-2026-10-14.md)。

## 当前发布主线

当前优先气体完整循环及可交付交互。Notes精确候选已完成限定freecycle和严重交互回归；Treble交叉和Donut孔洞完整动态仍开。液体内容物与气液共存保留为后续需求；独立后续事项可用空闲容量并行，不改变发布优先级。

用户`Sentinel_fee91c69f3b081919e82781b30b102af`确认：在Donut完成时，若Notes与Treble两者均仍找不到可用方案，当前版本可以同时不包含两者并将其延后；Donut仍是阻塞项。这是有条件许可，当前修复继续，不立即移除源码、资产或UI。

已完成的[本机 Notes Core 计时](data/investigations/notes-core-native-20261014/RESULTS.md)用精确 baseline `13730934` 与 candidate `fcfccd11` 各运行1000步，本机轨迹逐字相同、零拒绝。candidate 的 settle/compress/held 均值分别为17.214/30.872/97.150ms/1⁄240子步，baseline为22.337/67.753/542.160ms，仍超过约4.167ms子步预算。native与cloud从step400开始出现差异，原因未定位，不能据此推出硬件加速倍数、Mac FPS或发布性能接受。独立任务租约已释放，输入、结果、命令及完整恢复/Drive核验保留；旧空 timing 预留也已关闭。

| 层次/主题 | 当前事实 | 剩余边界与入口 |
|---|---|---|
| 本机已集成基线 | 产品/source整合基线commit `60999dd899895ab5674b3ca09ff5ef4f73304ab4`（本轮开始时HEAD），source `ed2766cfe64843d11a85f8fa9a7b0f0d56d2a733ab9390a5d7bc1120fee40b18`。cold修复a19cb79、gas修复46404b5是父链。 | [C1提交回执](data/exports/quota-window-20261013/c1-composed-native/integration/INTEGRATION-VERIFICATION.json)：457 source pins、生成身份和14路径一致；不是cloud全部候选已整合。 |
| 限定native验收 | C1组合五family：完整Release compile/link，35 gas、11 floor/cold、52 XCTest、softness100/default50各1920 World/GPU/video通过。 | [精确native结果](data/exports/quota-window-20261013/c1-composed-native/RESULTS.md)。未启动可见App、安装、分发签名、激活或用户存储迁移；目标七family未完成。提交前报告「未应用」已被提交回执覆盖。 |
| Notes runtime/严重交互 | 精确候选`d754fff3e477a14adf2faa6b41cee3e706e0b574c11e28d782cc8e2f271c65f6`在出生前持续启用，1920 freecycle及1920出生/挤压/保持/释放组合回归通过并获独立审计；late-held非刚性max0.126208mm，释放前40步max0.639115mm，678 contact安装、480/480 held、零pair/component构造。 | default-off是发布设置，非本次测试条件。仍有步内循环；后续精确本机候选 fcfccd11 的 held均值97.150ms/1⁄240子步，本机相对baseline轨迹全1000步一致，仍超预算；约766ms/步属于旧候选记录。本机与cloud存在尚未定位的step400起差异，均不能外推Mac FPS。可用性能、最终App策略/整合、通用family与本机合入未验。frame1494约1.85472mm近似已获单点认可的前驱视频，但新候选非逐位相同/未另获目检。[精确增量/归档pin](data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json)；严重回归31MB包已由父任务验证2031 payloads，非整体发布通过。 |
| Treble | 后续edge-projection候选重新出现交叉，问题仍开。r67 observer405 capsule匹配492接受帧后493拒绝及3361成员归档保留为历史。 | 无完整cycle/App发布接受。121至123 transient的非阻塞裁决不外推为整个Treble几何准入通过。 |
| Donut | 父任务报告较新cloud owner/CPU完整1920 cycle完成并备份；本机[限定GPU/Core结果](data/investigations/donut-native-gpu-20261015/RESULTS.md)现已完成，精确source `f6edfb9d…` / adapter `38195bfd…`，8夹具×3个512视图、169 omitted impulses，实际Float归属零差异。r67 case119/ring38记录保留其旧身份。 | GateA仍开：173 rounded-boundary refusals、ideal raster 14 missing/12 extra及field接受合同待解决；GateB未跑。没有World/native1920、App build/激活/UI/用户存储改动。v1租约已释放并完成冷保存、两份Drive包与补充包新鲜回读通过；独立v2已完成并释放：2180 cases的一次数值batch出现148个subnormal相关差异及31个nonfinite位输出，正常范围单独零差异，因此停止；未跑五视图/GPU夹具/AppGateB/World。v2主包与closeout新鲜回读通过，不能把v1归属结果外推为v2数值或发布通过。父任务现保持整个GPU主题活动预留：cloud指出Metal允许subnormal行为并准备完整consumer/validator续接；各阶段完成不再触发冷迁移，必要夹具/GPU值从已验证保存中复位，整体门仍开。[精确来源](data/investigations/storage-consolidation-20261014/docs/donut-native-parent-reservation-20261014.json)。 |
| SVG/曲线/绳 | r67分别保存SVG R3固定路径native authoring、curve library-only/apply-disabled与rope R6 default-off候选证据。 | 最终组合identity/provider/Localization和受影响验收未完成；曲线真实Sheet/面板未验，绳moving/rigid及dt/大扫掠限制保留。 |
| 长期输入 | ⌘整体固定+局部施力、可选触摸板按压/加力完整需求已放回[正常需求目录](docs/requirements/input-interaction-long-term-2026-10-14.md)。 | 系统点击基准读取/fallback、物理力标定、首次启用、整体固定具体语义与实现未验；SDK编译调查不是实际压力测试。 |
| 液体/材料尾部/opacity | 有静态或隔离研究，材料尾部成熟后可对仍开阻塞作同夹具A/B。 | 液体/气液共存延后；未批准live law、几何豁免、MAX改写，或宣称已实现湿态/运行渲染修复。 |

## 云端进度和发布身份

本轮取得并校验的cloud源为[r67 HANDOFF](data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)与[RECOVERY JSON](data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-RECOVERY.json)，快照时间`2026-10-14T05:55:51.817545+00:00`。它记录554个归档条目；本轮读取当前状态和相关supersession，没有下载/重验全部实验。源JSON自身仍写publication等待回读，本机接收SHA核对单独留档；该快照也不证明此刻background process状态。

父任务2026-10-14精确增量及[小型alignment packet](data/investigations/storage-consolidation-20261014/cloud/alignment-patch-20261014/README.md)提供d754fff3完整身份、freecycle与严重回归归档ID/SHA和前驱视觉认可ID；本轮只读取该小包，未重新执行/下载大型物理证据。它覆盖旧「严重回归pending」当前描述，不回写r67或先前增量。r67的27ad76 held1440通过/1920释放负面和3944 inner抵消仍是各自source/夹具的历史事实。

颈部柔软度现行含义是数值越大，越容易被气压和水重撑开并发生真实形变；用户`Sentinel_dca71d7623648191b514b23c0df28245`明确采用并作废旧Q71的时序解释。现有出生默认/单球覆盖存档仅记为实现历史，物理映射/参数/验收未在本轮完成。Git/GitAI保全且可追溯的历史整理已有[条件批准](data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json)；本轮已有小型文档与存储治理提交，未改变产品源码或发布验收身份。父任务已报告原生Git保全完成并解除本轮冻结；[完成回执](data/investigations/storage-consolidation-20261014/git-maintenance/object-conservation-after.json)记录前后对象/refs/index/admin守恒及fsck通过。原生打包阶段已关闭；GitAI六批历史capture、完整实际恢复及独立核验已关闭，原件/测试副本Stage14释放完成，短期Git写入HOLD已解除；133个标准包的实际独立恢复命令已全部通过。当前阶段状态以[日期化维护回执](data/investigations/storage-consolidation-20261014/README.md)为准。

本机1.2.2build16、2.1.0build22/build21、Dev及未提交legacy candidate五个raw包保留作对照；另外17个旧版本完整签名App已转入冷保存，实际独立恢复命令与全macOS metadata/原CDHash通过，见[精确恢复入口](data/archives/historical-versioned-apps-20261014/README.md)。包版本/目录名不等于当前已验收source/profile或用户日常运行实例。60999dd是已验证产品源码整合里程碑；后续文档/存储提交会推进Git HEAD，但不产生新的物理验收，不能称已完成正式七family发布。原namespace全体拒绝旧envelope，迁移选项是未实施提案。

## 本轮文档整合与下一入口

存储整理已在用户 `Sentinel_90a77cb3f7148191ba2582613285bba9` 要求的实际目录复查后完成本机文件验收。23个散落的任务目录已逐项保全移入 `data/investigations`，三个弃用命名空间已归为根部唯一边界；目录移动不等于内部冷数据处置或实际空间释放。全部33个非主工作树完成目录和重复字节核对，33个工作树的完整恢复、元数据和原生Git身份核验均已完成；26个普通/历史工作目录经受支持生命周期保全后已退役并删除可重建副本，7个托管工作树保留并等待其管理方受支持释放。任务文件夹内部可压缩/可废弃材料已完成分批保全与释放；全归档1257文件逐项审阅与133个实际恢复入口已通过；Donut v1/v2旧阶段已完成冷保全与缓存退役；随后父任务重新预留整体GPU主题直至显式关闭，续接输入按既有恢复证明复位并保留。正常Git路径整合及文档身份证据见日期化最终回执；79项预防测试通过，当前根弃用边界为空。三个具体Drive上传另列阻断，不把本机通过当作异地发布完成。此前r3包是中间保全快照，最终结果以日期化报告验收回执为准。

当前状态已压缩，旧完整状态/地图保全并有SHA；[PROJECT_MAP](PROJECT_MAP.md)集中导航代码、需求、cloud和恢复入口。原始产品需求未改写，25组现行要求覆盖产品全文和后续裁决，Q84至87记录新增长期输入、材料探索与有条件发布范围。证据矩阵、文档版本/hash与未定冲突在[data/docs](data/investigations/storage-consolidation-20261014/docs/)；本轮无产品源码/参数/asset变更；独立本机Core任务另有精确结果和释放回执，未由整理任务重跑。

整理与当前开发并行。继续由活动owner完成各自阻塞修复/精确组合；接回后按改变的source/profile/resource核验并更新本页及证据矩阵。存储本轮实际搬迁、压缩和回收量以协调者逐项回执为准，不由文档目录存在推断已清理。
