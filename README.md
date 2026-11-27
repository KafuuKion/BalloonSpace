# BalloonSpace

macOS桌面软体气球项目。项目当前暂停，本机生产源码基准对应1.5.17 build43；当前状态、源码身份和下一步统一见[PROJECT_STATUS.md](PROJECT_STATUS.md)。

## 从这里开始

- [共享项目指引](AGENTS.md)：各agent共用的工作方式和入口顺序。
- [目录职责与资料生命周期](PROJECT_LAYOUT.md)：源码、文档、数据、缓存和临时输出的统一定义。
- [现行需求](docs/requirements/confirmed-current.md)与[约束](docs/requirements/constraints.md)。
- [开发指引](docs/development-guide.md)与[当前源码地图](PROJECT_MAP.md)。
- [数据与历史尝试入口](data/README.md)、[历史源码和输入读取](data/investigations/project-cleanup-audit-20261115/preservation/README.md)。

## 当前保留内容

`Sources/`和`Tests/`保存产品源码、测试源码及固定夹具；产品资源与艺术源分别位于`Resources/`和`balloon-assets/`。过程资料、实验条件、结果和冷数据按`data/README.md`归题。普通临时测试输出使用系统临时目录。

`build/`保留1.2.2比较基线、1.3.0正式交付和1.5.17候选。当前SVGNext打包身份由`packaging/SVGNext-Info.plist`与`packaging/liquid/build-profile.json`确定；其他profile保留各自来源身份。

开发恢复时按现行profile选择构建、测试或运行入口。构建前先查对应说明与输入；临时缓存按项目规范生成。旧实验的代码、条件与结论通过历史入口查询。

上一轮[整理报告](data/investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)记录Git映射和保留集合。`__deprecated/`是用户可清空的回收目录，有价值的唯一内容先保留在正常项目目录。

### CLI（SVG QA 候选）

签包构建包含 `Contents/MacOS/balloonctl`。本候选的每次运行有独立的
`product-use/current-control.json`；从**要控制的运行**取其中的 `socket`，
再调用 `balloonctl list --socket "$socket" --raw` 或
`balloonctl settings.get --key defaultBalloonCount --socket "$socket"`。
不指定控制口不会误连旧版应用，旧版 CLI 的默认路径不变。
