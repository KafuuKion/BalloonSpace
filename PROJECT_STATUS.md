# BalloonSpace当前状态

本页记录 BalloonSpace 2D。2026-11-20 本机开发从冻结基线续接，Windows 移植保持冻结。2026-11-23 用户确认本机 2D 可以按独立职责并行推进，锁屏期间做离屏工作（`Sentinel_219525abcebc819190f5a489c50af459`）。

2026-11-25 用户明确授权本机推进 3D 模型、资产和物理，并新增独立的 Apple Silicon macOS 项目 BalloonBox（`Sentinel_c734b4b47af48191b6041d1dc502a342`）。BalloonBox 现阶段开发主要在本机完成，与 3D 资产和物理工作并行，按实际进展合流。

现行需求与约束见[确认需求](docs/requirements/confirmed-current.md)、[约束](docs/requirements/constraints.md)和[长期用户要求](docs/requirements/user-guidance-20261030/README.md)。

## 源码和交付身份

本机生产源码基准对应1.5.17 build43。2026-11-15交付核验记录348项生产输入，指纹为`e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a`；源基准原提交`c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b`映射为`3a8b386afbd4023933ee13fd1de07ddda8268a10`。[核验回执](data/investigations/project-cleanup-audit-20261115/FINAL-VERIFICATION.json)记录当时的输入、交付包与核验范围。保留的App为1.2.2比较基线、1.3.0正式交付和1.5.17候选。

当前源码及profile入口见[项目地图](PROJECT_MAP.md)。云端实验和本机基准各有来源身份，交换时沿既有CURRENT目录与记录核对，避免覆盖较新云端结果。

## 1.5.x 线：候选 1.5.20 build 46（原 Mac 的记录，2D 线未用）

本候选直接从冻结的 **1.5.17 build 43**（`8a34567eb13e14cdf69abad8dc5b2ee43830c3be`）续接，不叠加独立保留的 build 44（`87b7068d6`）或 build 45（`91b8d7e17`）。只选入两项源码：同一表面提交复用球间光照的等效半径（来源 `780703c48`），将本 App 的普通层级 Settings 窗纳入既有指针遮挡采样（来源 `1e949aac1`）。不改材料、物理、Dock 路由，不增加测试或诊断框架。

多球与高速耳拖暂未定位可下手的默认产品热区，不合入猜测性改动。未上屏、未做帧率验收、未发布。

## 2D 接续线（`claude/2d-continuation`）

2026-12-02 起按交接包 [`docs/BalloonSpace-2D-Handoff-2026-12-02/`](docs/BalloonSpace-2D-Handoff-2026-12-02/START.md)（PLAN 批次 A–C、BACKLOG 13 项）续做 2D 引擎：通用算法（七族同一算法）、物理与渲染提速、侧压/颈部/尖刺与堆入睡等，当时里程碑前新机制多为默认关的选项。现状与新进展见 [HANDOFF-PROGRESS.md](HANDOFF-PROGRESS.md)；2026-12-02 至 12-07 的逐条记录在 [2d-progress-log-20261202-20261207.md](docs/handoff/2d-progress-log-20261202-20261207.md)。接手的 agent 从[接手指引](docs/handoff/takeover-guide.md)开始。

**里程碑版本（2026-12-06）**：按用户 2026-12-06 13:50 的要求，在该分支上打标签 `2d-milestone-20261206`。内容、构建与测试命令、验证结果、已知边界和待用户决定的事项见[发布说明](docs/releases/2d-milestone-20261206.md)。dev 包为 1.5.102 build 152（`com.balloonspace.svg-next-candidate`），只在本机上屏冒烟过（2026-12-05 起，数据根放在 tmp），未做帧率与手感验收，未签名、未公证、未合入 `main`。后续进展：
- **Milestone 1**（`b316d2c5` / `9065f43a` / `884ba528`）已合入并推送至 `origin/claude/2d-continuation`，在 [待决定页](docs/reviews/pending-decisions-20261206.md) 记录决策与理由并激活已验证的物理默认与 App 改进；
- **Milestone 2**（R23 实时自定义材料曲线与 UI 选用、`applySurfaceForce` 2 cm 凹陷标定与 `.cursorPull` 向内片区锁定且维持 30 N / 0–50 N、Dock 非 AX 兜底与 Stack 排除、Force Touch 校准持久化 R05–R07、Sparkle 高光 R21、5 项中英日词条；Core 20/20 + App 33/33 + `feelknobs` 吻合 1.2.2）在本轮同步提交并推送；
- **Milestone 3 待办**：R24 便携/打包 Python+NumPy SVG 自定义形状生成、完整 Release `.app` 构建与实机上屏/截屏/帧率验收、`storage_check.py` 与按用户授权合入 `main`。

## 整理与后续

11月15日A-G整理记录见[最终报告](data/investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)。11月16日获批的入口、目录和历史检索调整见[执行记录](data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/README.md)；历史尝试见[查询入口](data/indexes/experiment-history.md)，原始源码和条件见[保全读取](data/investigations/project-cleanup-audit-20261115/preservation/README.md)。

旧状态全文按原字节保留在[历史副本](docs/handoff/entry-history-20261116/PROJECT_STATUS.md)，原标题、锚点及原行范围见[迁移表](data/indexes/document-history-map.json)。历史中的「当前」以记录时点解释。

## 待确认

后续产品恢复和验收按用户最新安排与[现行需求](docs/requirements/confirmed-current.md)确定。已有证据及开放事项按其对应版本和适用范围查阅。
