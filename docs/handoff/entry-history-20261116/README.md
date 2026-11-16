# BalloonSpace

macOS 桌面软体气球项目。当前发布重点是气体循环；液体和气液共存后延。实际已合入的本机源码、独立云端实验和未通过的发布门槛，以 [PROJECT_STATUS.md](PROJECT_STATUS.md) 的分类为准。

用户通用原则与开发约束的项目常驻入口是 [长期用户要求与原则](docs/requirements/user-guidance-20261030/README.md)。

开发入口是 [AGENTS.md](AGENTS.md)、[开发指引](docs/development-guide.md) 和 [源码地图](PROJECT_MAP.md)。需求入口是 [现行已确认需求](docs/requirements/confirmed-current.md) 和 [约束](docs/requirements/constraints.md)。完整历史产品规格及原始裁决保留，不能从旧测试通过推导当前版本已发布。

项目数据统一位于 `data/`，见 [数据索引](data/README.md)、[目录与恢复约定](PROJECT_LAYOUT.md) 和 [归档恢复索引](data/archives/README.md)。构建缓存使用 `data/build-cache/swiftpm/main` 或 `dev`；独立研究工作树位于 `data/worktrees/`。本次实际迁移与核验见 [2026-10-14 整理报告](data/investigations/storage-consolidation-20261014/README.md)。

常用开发命令：

```bash
./scripts/build_app.sh release
swift test --disable-sandbox --scratch-path data/build-cache/swiftpm/main
python3 scripts/dev/storage_check.py
```

打包版本只来自 `packaging/Info.plist`，现有版本化 App 在 `build/` 保留作对比。需要运行 App 时使用 `scripts/run_app.sh`；它会构建、打包并启动。离屏任务只构建和验证，不能调用启动入口。

提交只使用显式文件路径。大证据、二进制、缓存和归档包留在忽略的数据目录；任务结束时整合有用源码和当前摘要，登记证据及恢复入口，关闭临时缓存台账。`__deprecated/` 是待用户删除的可丢弃批次，不是恢复存储。
