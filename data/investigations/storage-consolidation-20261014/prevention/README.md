# 存储整理的构建入口与轻量预防

本目录记录2026-10-14存储统一中脚本侧的改动和验证。实际资料移动及逐项守恒清单从[本轮总入口](../README.md)进入；此处不发起删除、不修改冻结原始日志或产品源码。

## 入口与原消费者

| 现行入口 | 原路径依赖 | 当前路径 |
|---|---|---|
| `scripts/build_app.sh` | 正式包默认根`.build`；dev包`.build-dev` | 显式`--scratch-path data/build-cache/swiftpm/main`或`dev`。版本化App路径继续由Info.plist决定。 |
| `scripts/dev/test_fast.sh` | 默认`.build`；允许任意scratch覆盖 | 默认main；覆盖值只接受main、dev或登记为active的`tasks/<task-slug>`。测试构建与`--skip-build`复用同一scratch。 |
| `scripts/dev/profile_world2_startup.py`、`sample_world2_startup.py` | `.build/arm64-apple-macosx/release/BalloonSpacePackageTests.xctest` | `data/build-cache/swiftpm/main/arm64-apple-macosx/release/BalloonSpacePackageTests.xctest`。本轮未运行原生测试进程。 |
| `scripts/dev/export_source_handoff.py` | 旧`.build*`排除项，要求显式输出路径 | 默认`data/exports/BalloonSpace-source-handoff-2026-10-01.tar.xz`；已存在时继续拒绝覆盖。排除data下archives/worktrees/build-cache/build-evidence/exports、bare recipient、本轮raw receipts/cloud载荷及大于1MiB的data文本metadata。小型README/说明与源码脚本保留；Tests/Resources产品输入不受metadata阈值影响。 |

`scripts/run_app.sh`经build_app调用统一入口，本轮不启动App。`scripts/package_resources.sh`只复制运行资源，没有SwiftPM路径依赖。`packaging/`内没有活跃shell/Python构建脚本；Info.plist和版本未改。`scripts/dev/export_incremental_handoff.py`在本轮仓库不存在；封存导出载荷中的旧脚本仍按移动清单追溯。

## 只读检查

新增[`scripts/dev/storage_check.py`](../../../../scripts/dev/storage_check.py)，保留原有[`storage_preflight.py`](../../../../scripts/dev/storage_preflight.py)作为完整显式容量快照和预算工具。

- 根`.build*`、根编译产物/孤立任务目录和不受支持的scratch路径报告错误。
- 临时任务缓存必须有`task-variants.json`登记和项目内证据入口，完成后必须记录时间及实际处置；completed缓存不能再作为编译入口。main/dev/tasks及其任务child必须是真实目录，不能用forwarding symlink；封存legacy目录须按同一ledger的`legacy_variants`逐名关联证据入口，不能作编译scratch。
- 至少10GiB可用空间；缓存超过40GiB提醒人工复核。扫描限250000项/10秒，达到边界报告下界，不自动清理。
- 暂存Git对象按单件10MiB、整批50MiB阈值检查；使用`/usr/bin/git`、`GIT_OPTIONAL_LOCKS=0`、禁用external diff/textconv，不调用GitAI，不修改index，不读取暂存文件内容。编译产物、缓存与App不得提交。
- 当前入口文件的显式Markdown内部链接必须有目标；不递归历史报告、快照、worktree、deprecated或归档内容。归档主题须能从`data/archives/README.md`找到。
- 重复manifest只检查显式`--manifest`及data/归档索引的manifest链接，最多读取64MiB，每件16MiB；相同副本报告而不删除，跳过项列明。

完整说明与参数约定见[开发指引2.9](../../../../docs/development-guide.md#29-存储与swiftpm入口2026-10-14)。

## 验证与既有工作的保全

`validation.json`及`unittest.log`记录只读回归。57项storage回归通过，包含原有38项和新增19项；新增回归覆盖根目录污染、10GiB边界、任务登记/完成、临时路径逃逸或symlink、未选variant的forwarding symlink、缓存hardlink/alias计量与扫描边界、暂存大型二进制/编译产物/整批大小/特殊文件名/类型变化、内部链接与真实归档入口、重复manifest保留、源码导出排除和容量提醒。独立只读评审发现的5个漏检点均有负控回归覆盖。所有`git add`只发生在测试创建的临时Git仓库，未stage项目文件。Shell入口经`bash -n`检查，Python文件经AST解析。未编译Swift、未出包、未启动或打开App。

本轮开始时已有未跟踪`scripts/dev/storage_preflight.py`和`test_storage_preflight.py`，二者未编辑。前后SHA-256分别为`38ce3d51fe59d353f8f1cbf4e81bb614d1331caf589ced50f5a57143274da687`与`9d9f67b387951f2803bea20c7fecc9815fffbd6e573168253d60d3ba239990f7`，用于确认已有工作原样保留。

`during-migration.json`是移动进行中快照，不是整理后的最终合格回执；当时仍有待迁根缓存和compiler文件、待完成索引/文档链接，暂存Git添加为0。2026-10-14 07:06:09 UTC的`final.json`完整只读检查通过，无error或warning：根`.build*`与孤立任务输出均为0，117个当前内部链接无断链，10个归档主题均有实际恢复链接，2个当前manifest已检查且无重复/跳过，暂存Git添加为0。main/dev缓存元数据扫描完整，共15064项，逻辑1,013,136,684字节、分配1,038,794,752字节；可用空间22.42GiB，高于10GiB要求。07:06:11 UTC的main构建轻量预检同样通过。57项既有回归结果继续有效，本次只刷新完成后的存储/链接快照，没有重复运行测试、构建、启动App或stage项目文件。
