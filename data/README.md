# 数据与历史入口

目录职责以[PROJECT_LAYOUT.md](../PROJECT_LAYOUT.md)为准，项目状态与源码身份见[PROJECT_STATUS.md](../PROJECT_STATUS.md)。具体专题保留来源、输入、方法、结果与适用范围，跨专题查询从[历史尝试入口](indexes/experiment-history.md)开始；[2026-10-30项目交接overview](investigations/external-agent-handover-20261030/OVERVIEW.md)保留当时的整体状态与进展；历史源码和输入从[保全读取入口](investigations/project-cleanup-audit-20261115/preservation/README.md)进入。

## 保存位置

Drive中的旧ID、分卷顺序、差异包依赖与精简范围见[2D历史资料恢复](indexes/drive-2d-20261229.md)。[两版资料重组与恢复](indexes/drive-2d-20261229-repack.md)列出旧实验的逐组索引和恢复方式。

本机交付的压缩包及导出目录在`data/exports/lifecycle.json`登记。使用与[项目登记表](indexes/data-lifecycle.json)相同的`schema: 1`和`packages`字段，写明仓库相对路径、用途、保留状态、负责人、来源身份、恢复说明与引用。仅登记`data/exports/`下的直接子项，避免与项目登记表重复。交付包和本机登记表由Git忽略。

2026-12-19的7组历史资料按[Drive冷存索引](indexes/cold-archive-20261219.md)查原始位置。第04组仍用原7片。其他组按新包和对应依赖复核。现行程序、测试与历史查询使用正常目录中的文件。

- [investigations](investigations/)保存各专题调查、实验条件、结果和必要恢复输入；[tests](tests/)保存既有测试记录。
- [archives](archives/README.md)保存冷载体和恢复说明；[indexes](indexes/)保存可检索的身份、路径与生命周期索引；`exports/`保存对外交付和回执（只在原 Mac 本地，从未进入 Git）。
- 许多专题和索引里的证据链接指向 ignored 或只在原 Mac/Drive 上的资料（`git log --all -- <路径>` 为空）。在别的检出里缺失是预期的，不要当成断链删掉。
- 新的一般测试数据使用系统或执行环境临时目录的任务子目录；较高价值且需要暂留的数据使用ignored的`data/test-data/untracked/<task>`；写入后经确认极高价值的数据按[测试资料规则](test-data/README.md)晋升。旧`data/tmp/test-data`保持历史位置，不作为新默认。
- `data/build-cache/swiftpm/`保存项目约定的main、dev和已登记任务缓存；`data/build-evidence/`保存简短且有身份的证据。独有源码、检查点和恢复输入按实际专题持久保存。

## 历史与清理

整理时按owner、活动状态、价值、唯一性和实际恢复来源处理。`__deprecated`是可清空回收目录，有价值内容先保存在正常目录。载体与路径变更按[项目指引](../AGENTS.md)记录并核验，冻结原件保留原路径文字。

11月15日整理见[最终报告](investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)，后续整理见[执行记录](investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/README.md)。本页原阶段记录保存在[历史副本](../docs/handoff/entry-history-20261116/data/README.md)，原标题、锚点与原行范围见[迁移表](indexes/document-history-map.json)。
