# BalloonSpace

BalloonSpace是运行在macOS桌面的软体气球应用。当前版本为2.0.2 build 178，使用V3二维求解器。当前进展见[项目状态](PROJECT_STATUS.md)，历史记录见[交接进展](HANDOFF-PROGRESS.md)。

## 从这里开始

- [共享项目指引](AGENTS.md)：各agent共用的工作方式和入口顺序。
- [目录职责与资料生命周期](PROJECT_LAYOUT.md)：源码、文档、数据、缓存和临时输出的统一定义。
- [现行需求](docs/requirements/confirmed-current.md)与[约束](docs/requirements/constraints.md)。
- [开发指引](docs/development-guide.md)与[当前源码地图](PROJECT_MAP.md)。
- [数据与历史尝试入口](data/README.md)、[历史源码和输入读取](data/investigations/project-cleanup-audit-20261115/preservation/README.md)。

## 当前保留内容

`Sources/`和`Tests/`保存产品源码、测试源码及固定夹具；产品资源与艺术源分别位于`Resources/`和`balloon-assets/`。过程资料、实验条件、结果和冷数据按`data/README.md`归题。普通临时测试输出使用系统临时目录。

## 构建与验证

在macOS 26或更高版本上，从仓库根目录运行。版本号见[Info.plist](packaging/Info.plist)，源码清单见[编译配置](packaging/liquid/build-profile.json)。

```bash
bash scripts/dev/run_release_tests.sh
BALLOON_SWIFTPM_SCRATCH_PATH="$TMPDIR/balloonspace-build" bash scripts/build_app.sh release
```

App输出到`build/BalloonSpace-2.0.2.app`。Git忽略本机构建产物。旧资料恢复见[两版资料重组与恢复](data/indexes/drive-2d-20261229-repack.md)、[12月26日索引](data/indexes/recovery-20261226.md)和[12月19日索引](data/indexes/cold-archive-20261219.md)。

## 命令行

启动App后，使用包内的`balloonctl`查看运行状态和当前设置。多个版本共用默认控制接口时，先核对`ping`返回的提交号。

```bash
ctl=build/BalloonSpace-2.0.2.app/Contents/MacOS/balloonctl
"$ctl" ping --raw
"$ctl" list --raw
"$ctl" settings.get --key continuousInflationMaxMultiplier
```
