# BalloonSpace目录结构与候选处置审阅

核对时间：2026-11-16。以`project-inventory.jsonl`为候选范围，在`data/`和`docs/`逐项重新读取目录、符号链接及文件元数据；未读回收站，未哈希内容。精确路径清单、每条元数据及统计见`raw/structure-retirement-candidates.json.xz`。以下为核对与建议，清单中的任何对象仍须核对用途、引用、保全及授权后分批处置。

## 数量与空间

|范围|当前数量|逻辑字节|分配字节|说明|
|---|---:|---:|---:|---|
|空叶目录|10,189|652,096|0|只计当前没有任何直接目录项的目录，目录自身元数据；不等于可回收空间。|
|失效符号链接|304|42,302|0|217位于investigations，87位于exports；统计链接自身，不跟随目标。|
|无完整标准App结构的.app目录|35|见下|见下|35个均无`Contents/Info.plist`；34个有空`Contents/MacOS`，1个没有该目录，无法从plist确认原主可执行文件名。|
|上述App内常规文件并集|115|167,044,210|167,276,544|115个不同设备/inode；按路径并集计算，未重复计入内嵌Python.app。34个外层App根包含35个.app目录。|

App内的JSON等数据可能是唯一来源、输入或恢复资料。体积属于现有文件所报字节，并非已验证重复字节或实际释放量。35个候选不等于35个可删除的完整应用；无plist及空MacOS说明现存树的完整性，历史用途和保全状态需按主题审查。空目录和断链还可能属于冻结证据的原始结构、运行脚本输入或故意构造的测试条件。

## 集中区域

空叶中，`data/exports/ordinary-r7-two-heart-gravity-native-2026-10-09`有3,887个，`data/exports/storage-lifecycle-2026-10-08`有393个；`data/investigations/native-2d-continuation-20261105`有488个，`red-current-2026-10-01`有350个，`island-parallel-2026-09-30`有340个。前者可见`run-stage-r3/tmp/TemporaryDirectory.*`、`home/Library/Developer`等历史运行环境嵌套，宜按独立阶段核对目录清单与引用，不将同一主题的README、输入、结果和版本阶段整体扁平化。

失效链接集中于`data/investigations/red-cohort-2026-10-01`93条、`curve-editor-entry-native-20261013`77条、`curve-native-acceptance-20261013`43条。应先逐组判断其为历史候选映射、当前调用入口还是测试负控，再通过现有来源保全和迁移映射确认；不能仅凭目标当前不存在断言原数据不可恢复。

App残留最多的主题是`data/investigations/cloud-composed-native-20261113`，15个.app目录包含内嵌Python.app；另有菜单栏探针5个、`native-2d-continuation-20261105` 5个、SVG预览4个。每个目录所含文件、字节、是否嵌套与当前MacOS状态见JSON。路径、文件及目录总数都不等于可删除对象数量。

## 目录职责与发现入口

当前14个实际`data/`一级子目录均在`data/indexes/data-lifecycle.json`中列有用途，没有发现完全未登记职责的现存一级域。`data/perf`、`data/physics`、`data/research`和`data/tests`分别仅以「既有性能」「既有物理研究/证据」「既有研究参考」「既有测试证据」描述，和按专题保存实验的`data/investigations`之间缺少具体收录边界及示例；建议补一份简短路由说明，优先复用现存主题而非移动历史载体。`data/tmp`登记的项目内默认测试路径与`AGENTS.md:36`的系统临时目录覆盖冲突，且`data/test-data/README.md`及helper仍用项目内默认路径，应以最新用户覆盖为准统一文档和实现。

`docs/`按`requirements`、`handoff`、`reviews`等用途划分，同时存在`docs/svg-import-foundation-2026-10-01`、`docs/svg-import-preview-2026-10-01`、`docs/svg-parser-sharing-2026-10-01`三个直接位于根下的主题目录，且各有对应的`data/investigations/`证据主题。它们是文档与执行证据的跨目录分布；同主题并存本身不足以证明内容重复。建议在统一主题索引中并列链接其文档、实验记录及后继，只有确认内容同源和引用后才考虑整理。

`data/README.md`前置大量逐日历史更新，通用「Project data index」从第844行开始；`PROJECT_STATUS.md`和`PROJECT_LAYOUT.md`开头已有最新暂停清理覆盖说明，但旧段落保留形成时的状态。建议增加简短可检索目录或当前主题入口，以日期、阶段和来源区分历史；原报告与冻结回执保留原路径与原文。

## 推荐次序

1. 先统一新测试数据默认路径及脚本；保留`data/test-data/untracked`和明确晋升规则，并核查`data/tmp/test-data`中审计回执及恢复输入。
2. 以JSON清单为候选，按上述高集中主题分别核对引用、当前用途、保全入口和权限；空壳、失效链接、App资源分别处理，记录精确路径与结果。
3. 给一级域补职责边界及跨`docs`/`data`的主题索引。保留已经有明确实验版本和前后继意义的嵌套，不进行全树格式统一。

本轮没有移动、删除、修复链接或执行构建、测试。当前元数据读取无报错；是否存在未纳入清单的新建路径及各候选的业务价值，需在实际处置前重新核对。
