# BalloonSpace项目地图

本页指向当前源码和维护入口；项目状态和源码身份见[PROJECT_STATUS.md](PROJECT_STATUS.md)，目录职责见[PROJECT_LAYOUT.md](PROJECT_LAYOUT.md)。

## 当前源码与资源

- [Package.swift](Package.swift)按[liquid build profile](packaging/liquid/build-profile.json)选择源码与编译标志，包含BalloonCore、BalloonMeshKit、BalloonWorld2、BalloonSpace、OrientationEnvironment、`balloonctl`（CLI）与 2D 线的无头探针 `sidepress-probe`（`scripts/dev/sidepress-probe`）。自 2026-12-05（2c8dcd8d）起 Package 有三个 release 测试目标：BalloonCoreTests、BalloonMeshKitTests、BalloonSpaceAppTests，用 `scripts/dev/run_release_tests.sh --filter <套件>` 运行；[Tests](Tests/)另保存绑定历史源码的夹具。
- [Sources](Sources/)保存各模块及工具源码；[Resources](Resources/)为产品资源，[balloon-assets](balloon-assets/)保存艺术源及生成参数，[packaging](packaging/)保存profile与版本配置。具体打包选择按实际profile和脚本读取。
- [scripts](scripts/)包含构建、开发、资产与历史工具；区分只读检查、构建运行与会写入资源或数据的操作。工程约定见[开发指引](docs/development-guide.md)。

## 需求、数据和历史

- [现行需求](docs/requirements/confirmed-current.md)、[约束](docs/requirements/constraints.md)、[长期用户要求](docs/requirements/user-guidance-20261030/README.md)。
- [数据入口](data/README.md)、[历史尝试查询](data/indexes/experiment-history.md)、[历史源码与条件读取](data/investigations/project-cleanup-audit-20261115/preservation/README.md)、[恢复索引](data/archives/README.md)。
- 本页原路线与时间点记录见[历史副本](docs/handoff/entry-history-20261116/PROJECT_MAP.md)；原标题、锚点和原行范围见[迁移表](data/indexes/document-history-map.json)。
