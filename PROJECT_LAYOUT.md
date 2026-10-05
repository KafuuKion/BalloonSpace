# 项目目录、外部存储与归档恢复

本页是项目目录职责、外部数据根和归档恢复的统一入口。源码模块与历史进度继续以 [`PROJECT_MAP.md`](PROJECT_MAP.md) 和 [`PROJECT_STATUS.md`](PROJECT_STATUS.md) 为准；`PROJECT_MAP.md` 保留原有架构/进度内容，本页不重画代码架构图。

## 项目内主要职责

| 路径 | 用途 |
|---|---|
| `Sources/`、`Tests/`、`Package.swift` | SwiftPM 产品源码、测试和包配置。 |
| `Resources/`、`balloon-assets/` | 正式运行资源与其美术源文件。 |
| `scripts/`、`packaging/` | 开发、验证、构建/启动入口与打包元数据。 |
| `docs/` | 需求、设计、评审和交接文档。 |
| `data/` | 项目内的小型证据索引、必要的源码与验证脚本；大型原始结果按审核后的逐文件清单外置。 |
| `build/` | 版本化 `.app` 对照产物；保持原位。 |
| `exports/` | 原有出站包与侧车文件；本次只复制试点，原路径和调用方继续有效。 |
| `.build*` | 混合构建缓存及历史证据；忽略规则或目录前缀不代表可清理。不得整根删除混合目录。 |
| `.claude/worktrees/` 及其他注册 worktree | 由 Git worktree 生命周期管理；不手工移动或删除。 |

## 本机外部数据根

- 本机默认根：`~/Documents/Dev/BalloonSpace-data`。本页建立的是静态约定；不设置全局 shell 变量、自动任务或 GitAI 配置。
- 未来工具如显式使用 `BALLOONSPACE_DATA_ROOT`，必须把它当作**绝对路径**覆盖值。未设置时，这台 Mac 才采用上面的本机默认根；相对值、不可访问值应报错，不退回 `/tmp`。
- 云端/其他机器须各自明确配置其根路径，不继承或假设可访问这台 Mac 的绝对路径。当前没有脚本自动解析或创建该变量。

| 外部子目录 | 用途；目前状态 |
|---|---|
| `exports/` | 可交付源码包及精确匹配的清单/校验侧车；本页下方记录一个已核验副本。 |
| `archives/` | 经批准冻结的历史资料包；既有归档继续留在原位置，不在本轮二次搬迁。 |
| `investigations/` | 经审核的研究输入与原始实验结果；必须按具体文件映射迁移。 |
| `build-cache/swiftpm/` | 确认空闲、可由对应源码/清单/工具链重建的 SwiftPM 缓存；缓存不作为证据归档。 |
| `build-evidence/` | 不能由当前源码和工具链完整重建的诊断 App、执行文件及基线证据。 |
| `source-handoff/verification/` | 交接包验证用的嵌套 Git 仓库或接收端证据；Git 数据原样保全。 |
| `source-snapshots/` | 独有源码快照、包清单、版本身份和恢复说明。 |
| `asset-certification/` | 冻结形状资产、生成参数与静态认证材料；不由目录整理任务重生成或修改。 |
| `indexes/` | 小型机器可读复制/校验回执；具体归档用途索引仍以项目中的主题 README 为准，避免复制第二套权威叙述。 |

这些目录只是用途边界，不赋予删除或迁移权限；除 `exports/`、`indexes/` 中本页记录的试点文件外，目录骨架当前为空。新主题以小写 kebab-case 命名；原包名、版本、commit 和成员相对路径原样保留。目标若已存在即停止并审核，不覆盖、不猜测替代名。

## 现有归档入口与恢复限制

- [`data/archives/temporary-recovery-2026-10-05/README.md`](data/archives/temporary-recovery-2026-10-05/README.md) 是四个临时恢复归档及校验资料的现有权威入口；复用其中的清单、命令和边界，不复制一份索引。Native/G2 冷恢复内容与 Git 状态已核验，但普通用户不能恢复部分 `gid=0` 元数据，相关两棵注册 worktree 原件必须保留，不能据归档通过推导出可清理。
- [`data/archives/git-ai-fixed19-preservation-2026-10-05/README.md`](data/archives/git-ai-fixed19-preservation-2026-10-05/README.md) 记录其独立保全包与恢复入口；它不是完整 GitAI 服务状态备份。
- `data/archives/` 下其他主题继续用各自 README 说明原路径、用途、证据和限制。`PROJECT_MAP.md` 仍按其既有时间顺序记录架构与进度。

## 本次待清理资料边界

本次已通知用户的32根普通资料待清理批次，只把已指定项目先移动到唯一暂存位置 `~/Documents/Dev/BalloonSpace/__deprecated/storage-cleanup-2026-10-05/`；最终删除由用户本人执行。该日期目录只对应本次批次，用户可能清空，不能作为未来批次的永久收集目录，也不能追加新资料。未来若需新批次，须另列精确路径边界并单独审阅；不得把整个 `__deprecated/` 视为可清空。`__deprecated/.DS_Store` 与 `__deprecated/storage-review-2026-10-05/` 均排除在本次批次之外。归档包、manifest、index 与控制文件继续留在项目树外的既有位置，不随待清理资料移动。

现有恢复入口继续使用两处已保全包及其控制资料：`~/Documents/Codex/2026-10-04/task/BalloonSpace-temp-recovery-2026-10-04/compressed-archives-2026-10-05/`（含 `metadata/` 与包内 `__BALLOON_ARCHIVE_METADATA_20261005__` 控制文件）和 `~/Documents/Codex/2026-10-05/task/BalloonSpace-git-ai-preserved-2026-10-05/attempt-02/`。不得为本次批次或任何尚未审阅的未来批次重建旧文件或移动这些包与控制资料。

每项外置资料应在项目索引或主题 README 中记录：状态（`已验证`、`待验证`、`已知缺失`）、精确源/目标相对路径、用途、版本/commit、文件数/逻辑字节数、清单与 SHA-256、依赖、准确恢复入口、已知排除项和核验时间。用户裁决原文没有定位时，明确标记缺失并保全候选证据；不可从资产内容或目录名反推裁决，也不可把“已知缺失”改写成可丢弃。

## 已验证复制试点：2026-10-01 源码交接包

这是只复制的归档样例。源文件和现有调用路径继续保留，未改导出脚本或历史 README。

| 精确源 | 精确副本 | 大小与校验 |
|---|---|---|
| `exports/BalloonSpace-source-handoff-2026-10-01.tar.xz` | `$BALLOONSPACE_DATA_ROOT/exports/BalloonSpace-source-handoff-2026-10-01.tar.xz` | 135,645,624 字节；SHA-256 `1ddcb1cc9976d3b08e0f2f563ab68669bee7472f54017d00defa4d772d357d4e`。 |
| `exports/BalloonSpace-source-handoff-2026-10-01.tar.xz.manifest.json` | `$BALLOONSPACE_DATA_ROOT/exports/BalloonSpace-source-handoff-2026-10-01.tar.xz.manifest.json` | 8,709,520 字节；SHA-256 `37b1a848c8931709935e6b74f16f44b91e4df59a4db40344d318490dd67a6663`。 |
| `exports/BalloonSpace-source-handoff-2026-10-01.tar.xz.sha256` | `$BALLOONSPACE_DATA_ROOT/exports/BalloonSpace-source-handoff-2026-10-01.tar.xz.sha256` | 112 字节；SHA-256 `f574ce672e8fdaaa01e2c89e2bf819a3b9e25e1c1c5738ca693dfac18c5d3c87`；旁车内指向 tar.xz 的 SHA 与实测一致。 |

包成员为 23,276 个普通文件、解压逻辑大小 1,191,472,260 字节，单一顶层目录 `BalloonSpace-source-handoff-2026-10-01/`，内含 `START_HERE.md`、`v1-1.2.2-build16-d9075a6/`、`v2-2.1.0-build5-372efc0/`、`current-research-overlay/` 与 `export-manifest.json`。commit 身份分别为 `d9075a688d43ab5ba6e7992a0513fe8756ee8e26`、`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`；overlay 为 2026-10-01 工作树快照，不属于上述提交。

独立校验回执：`$BALLOONSPACE_DATA_ROOT/indexes/exports/source-handoff-2026-10-01-copy-verification.json`（本机实际文件：`~/Documents/Dev/BalloonSpace-data/indexes/exports/source-handoff-2026-10-01-copy-verification.json`）。其中记录三件源/目标文件的 SHA、外部与包内 manifest 身份、冷恢复成员检查、结果和已知排除项。现有项目侧验证记录仍在 `data/source-handoff-2026-10-01/verification.json` 与 `delivery-audit.json`。

恢复到一个新建、空的临时目录（此命令只用于临时校验，不把 `/tmp` 当作资料存储根）：

```bash
restore_root="$(mktemp -d /tmp/BalloonSpace-source-handoff.XXXXXX)"
tar -xJf "$BALLOONSPACE_DATA_ROOT/exports/BalloonSpace-source-handoff-2026-10-01.tar.xz" -C "$restore_root"
```

冷恢复后按归档内 `export-manifest.json` 核对所有记录路径的文件数、字节数和 SHA；核对外部与嵌入 manifest 的 JSON 内容一致，检查 `SOURCE_COMMIT.json`。该包刻意不含 `.git` 历史、构建缓存、部分图片/视频/用户态数据及内嵌压缩包；它是可读源码快照，不是完整仓库副本。1.x/2.x 的 Git 历史依赖源仓库中记录的提交；macOS 原生框架与性能仍须在合适 macOS/Swift 环境单独验证，本次没有构建或启动 App。

## 其他迁移计划的更正与门槛

既有审计包中的其余路径建议都未执行，含占位符或通配符的建议不构成可执行迁移清单：`release-contract-g0-g3-math-red-2026-10-01/`、`notes-creep-2026-10-01/runs/`、`rehaul-2026-09/behavior-prototype/`、`sparse-refactor-research-2026-10-01/`、`scalar-buffer-candidate-2026-10-01/`、`red-cohort-2026-10-01/`。未来若请求处理，须逐文件枚举精确相对路径、文件类型/模式、大小、单次源 SHA、唯一目标、现有消费者和反向恢复路径；目标冲突、链接或用途未明时停止。

具体更正如下：

- `.build-svg-parser-sharing-2026-10-01/read-original` 已核实为 **3,450,960 字节的 arm64 Mach-O 普通可执行文件**，不是目录。若未来获准归档，映射对象须保留可执行位，目的文件名和校验需单列；不得把它当作目录移动。
- 以下三个 nested `package/.build` 都是包内缓存目录：`data/investigations/scalar-buffer-candidate-2026-10-01/package/.build/`、`data/investigations/sparse-refactor-research-2026-10-01/candidate/package/.build/`、`data/investigations/sparse-refactor-research-2026-10-01/candidate-input-signature-v2/package/.build/`。仅当确认其具体子项是可再生 SwiftPM 输出且没有运行者时，才可讨论清理这些缓存子项；不得删除父 `package/`、Package.swift、候选源码、输入签名或实验资料。
- `runs/**/measurements`、`<topic>/<variant>`、`<raw outputs>`、`<同相对路径>` 均为未落实的描述，不能用于 shell/glob 移动，也未指定唯一目标。原计划的这些数据迁移全部暂停，等待新的逐文件表、目标冲突检查和消费者复核；本次没有为它们创建替代的大型数据目录。
- 纯缓存候选仍须检查历史 `Package.resolved`、`workspace-state.json`、`checkouts/`、`repositories/`、`artifacts/`、未提交改动和独有二进制证据，并确认无活动句柄。根 `.build` 为混合目录，nested 实验包含源码；不能按名称或忽略状态整根清理。
