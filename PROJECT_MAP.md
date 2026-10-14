# BalloonSpace项目地图

核对日期：2026-10-14。当前阶段看[PROJECT_STATUS](PROJECT_STATUS.md)，目录和外部/归档恢复看[PROJECT_LAYOUT](PROJECT_LAYOUT.md)。整理前的完整326行地图逐字节保全为[历史地图](data/archives/project-map-through-20261013.md)；其中旧source、build、分工和「当前液体」段只按记录日期阅读。产品/source整合基线60999dd（本轮开始时HEAD）、source ed2766的接受范围见[提交回执](data/exports/quota-window-20261013/c1-composed-native/integration/INTEGRATION-VERIFICATION.json)，cloud恢复以r67为基线，较新父任务增量另见当前状态，不按文件名猜版本。

## 接手入口

| 路径 | 用途与边界 |
|---|---|
| [AGENTS.md](AGENTS.md)、[CLAUDE适配入口](CLAUDE.md)、[development-guide](docs/development-guide.md) | 共享工作规范；最新用户裁决和当前状态优先，旧时间点门/分工不自动恢复。 |
| [confirmed-current](docs/requirements/confirmed-current.md)、[constraints](docs/requirements/constraints.md) | 已读来源中的现行需求、状态分类、优先级与执行约束；不冒称全部实现或穷尽历史。 |
| [原始需求v1](docs/requirements/BalloonBoard-requirements-v1.md)、[Q口径](docs/requirements-open-questions.md) | 保留Word机械转换全文和逐次确认/覆盖；Q84至87为2026-10-14新增需求/有条件发布范围记录。 |
| [长期输入原文](docs/requirements/input-interaction-long-term-2026-10-14.md) | ⌘整体固定+局部施力、可选触摸板按压/加力、物理压力纠正和SDK限定调查；精确bundle正文副本。 |
| [整合交接](docs/handoff/workspace-consolidation-2026-10-14.md) | 当前本机/cloud边界、来源版本、SHA、冲突与本轮检查范围。 |
| [r67 HANDOFF](data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-HANDOFF.md)、[r67 JSON](data/investigations/storage-consolidation-20261014/cloud/BalloonSpace-CURRENT-RECOVERY.json) | 2026-10-14T05:55:51.817545Z cloud恢复/实验快照；历史字段与未集成candidate保持区分。 |
| [文档证据](data/investigations/storage-consolidation-20261014/docs/) | 来源hash/阅读范围、需求矩阵、冲突、整合前后校验。大型实验不从这里批量复制。 |
| [精确后继增量](data/investigations/storage-consolidation-20261014/docs/notes-parent-delta-20261014.json)、[alignment来源](data/investigations/storage-consolidation-20261014/cloud/alignment-patch-20261014/README.md) | d754fff3出生前启用的freecycle/严重回归、前驱frame1494认可范围、Q71用户纠正、后续hole反例及Donut完成时两者均无可用方案才可同时延后Notes/Treble的用户裁决；Notes约766ms/步是初步cloud Core计时，不是Mac FPS/最终性能通过。 |

## 源码模块与产品资源

当前目标以[Package.swift](Package.swift)实际声明为准，以下是目录职责，不是功能验收表。

| 路径 | 当前职责 |
|---|---|
| `Sources/BalloonCore/`、`Tests/BalloonCoreTests/` | 无GUI物理、气体/材料/几何、公开命令与快照；legacy与NC7不同profile并存，实际消费路径看defines/capability。 |
| `Sources/BalloonWorld2/`、`Tests/BalloonWorld2Tests/` | World2联合求解、产品桥与相关验证；目录存在不证明普通daily启用World2。 |
| `Sources/BalloonMeshKit/`、`Tests/BalloonMeshKitTests/` | SVG/网格/三态资产准备、候选与作者数据；静态准备/认证与动态准入分开。 |
| `Sources/BalloonSpace/`、`Tests/BalloonSpaceTests/` | macOS AppKit/Metal、窗口追踪/层级、输入、菜单、设置、持久化、IPC、profile entry。 |
| `Sources/balloonc/` | 资产管线CLI；共享SVG解析器由MeshKit提供。 |
| `Sources/balloonctl/` | 本机CLI与Unix域socket控制。 |
| `Sources/balloonbench/` | 基准/测量入口；harness时间不等于GUI FPS。 |
| `Resources/NC7/`、`packaging/NC7Ordinary1xStable-source-pins.json` | 冻结NC7几何/index及source/profile绑定；视觉geometry标签不是独立动态/产品激活许可。 |
| `Resources/meshes/`、`balloon-assets/`、`Resources/` | legacy七形状mesh、原SVG及正式图标/语言等运行资源；不同资产SHA的结果不混用。 |
| `scripts/`、`packaging/` | 构建、身份/验证、开发测量与打包元数据；精确使用选定profile，版本化App旧包保留。 |

更细文件职责与旧开发/测量工具索引见[历史地图§源代码及工具](data/archives/project-map-through-20261013.md)，旧工具/来源目录若已迁移再按当前layout/映射查找，不能据历史路径直接运行旧任务。

## 原生证据、候选与历史

- [C1组合native](data/exports/quota-window-20261013/c1-composed-native/RESULTS.md)及[Git提交回执](data/exports/quota-window-20261013/c1-composed-native/integration/INTEGRATION-VERIFICATION.json)：60999dd/ed2766五family限定验收及恢复。
- [floor/cold native](data/exports/quota-window-20261013/floor-cold-restore-native/NATIVE-REPORT.md)、[gas native](data/exports/quota-window-20261013/gas-replacement-native/REPORT.md)：a19cb79/46404b5父链与原失败/修复范围；C1组合结果是其后继。
- `data/exports/quota-window-20261013/`、`data/source-candidates/`、`data/investigations/`：候选、源恢复和实验入口，按各自README/source/profile读取，不按目录新旧判接受。
- [data/archives](data/archives/)及其主题README：历史证据、已冻结资料与恢复限制；[完整旧状态](data/archives/project-status-through-20261013.md)保留全部原时间顺序。
- `build/`是版本化App对照；`data/exports/`是出站交付及原回执。当前搬迁/归并仅按[PROJECT_LAYOUT](PROJECT_LAYOUT.md)和本次协调者的精确路径manifest处理，`__deprecated`不得成为唯一有用副本。

本机继续工作用项目主checkout和`data/build-cache/swiftpm/main/`；实验App须选择明确分支/source/profile。[worktree精确映射](data/investigations/storage-consolidation-20261014/git/worktree-relocation-map.json)给出各自位置，不能把60999dd历史产品基线当所有新实验的编译源码。保全且可追溯的Git/GitAI历史整理已有条件授权，当前文档owner不写Git状态。
