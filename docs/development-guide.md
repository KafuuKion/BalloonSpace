# BalloonSpace开发指引

本页保留现行工程工作约定。开始前阅读[当前状态](../PROJECT_STATUS.md)、[确认需求](requirements/confirmed-current.md)、[约束](requirements/constraints.md)、[长期用户要求](requirements/user-guidance-20261030/README.md)及[项目指引](../AGENTS.md)；较新的用户确认覆盖旧任务安排。目录职责见[PROJECT_LAYOUT.md](../PROJECT_LAYOUT.md)。

## 1. 文档与工程

重要决策、来源、适用范围、运行结果及下一步写入相应专题，当前状态维护一个主要入口。保留原始需求、被取代的决策、失败和开放事项；生成的报告改源程序或数据后再生成。依据应能追溯到输入、脚本、版本和结果。

保留他人未提交工作，明确文件写入owner；Git操作按当前授权及项目指引执行。修复覆盖实际问题和任务范围，验证针对具体失败和受影响行为。涉及产品需求或关键判据不清晰时先核对来源和用户确认。

产品使用公开macOS API，禁止私有API。〔注 2026-12-07：已由用户 2026-10-17 的[私有 API 政策](requirements/private-api-policy-2026-10-17.md)取代：显著提升性能或让实现方便、稳定很多时可以接受，但需确认兼容性。§3.5 的私有 API 检查按该政策理解。〕涉及物理模型的实现和验收依当前需求、算法语义与对应证据；旧模型的固定轨迹、任务夹具或数字按其历史版本解释。对设置、单位、线程边界和资源更改，检查相关调用及用户可见行为。

## 2. 工作规范

### 2.7 长时间跑数的额度纪律

预计单次至少1小时的跑数交由用户在本机执行；预计30至60分钟先估算后决定。运行请求记录任务标识、时间、目的和输入或构建、可运行的一行bash、时长及依据、输出位置与识别规则。长任务增量保存进度及结果，记录中断位置，避免静默轮询或空转等待。具体执行仍服从当期授权及资源安排。

### 2.9 存储与SwiftPM入口（2026-10-14）

日常及dev构建缓存分别使用`data/build-cache/swiftpm/main/`和`data/build-cache/swiftpm/dev/`。隔离任务缓存使用`data/build-cache/swiftpm/tasks/<task-slug>/`，按项目指引登记生命周期；不在项目根新增`.build-*`。设置`BALLOON_SWIFTPM_SCRATCH_PATH`可把构建放到系统临时目录：2D 线都这样构建，`scripts/dev/run_release_tests.sh`默认也用系统临时目录。父级活动预留结束前保护所需源码、夹具和缓存。

普通新测试数据使用系统临时目录中的任务子目录；较高价值和极高价值资料按[测试资料规则](../data/test-data/README.md)保留及晋升。保留唯一源码和必要恢复输入到具体专题。

在明确里程碑或最终验收执行`python3 scripts/dev/storage_check.py`，记录结果；本机至少保留10GiB可用空间。SwiftPM缓存4GiB与GitAI日志1GiB为owner复核提醒，不自动清理。保全、清理、归档与历史路径按[项目指引](../AGENTS.md)、[数据入口](../data/README.md)和[恢复索引](../data/archives/README.md)执行。

## 3. 技术与验证

当前SwiftPM模块、源码选择及编译配置以[Package.swift](../Package.swift)和[liquid profile](../packaging/liquid/build-profile.json)为准。跨线程与模块接口应维持明确的数据和所有权边界，物理单位与坐标转换应在对应接口中明确。执行前核对具体profile、输入、工具链与输出身份。

现行 Package 自 2026-12-05 起有三个 test target：BalloonCoreTests、BalloonMeshKitTests、BalloonSpaceAppTests。用 `scripts/dev/run_release_tests.sh --filter '<套件正则>'` 以 release 只跑相关套件，2D 线的确切命令见[接手指引](handoff/takeover-guide.md)第 3 节。[Tests](../Tests/) 中另有绑定历史源码的夹具。旧分层全量运行器和 World2 原型验证不再是现行入口，历史记录及原命令仍可从旧提交恢复。安排验证前，先确定不做是否会妨碍解决这个具体问题、取舍修复或交付；如不妨碍则不跑，不重做已有的有效证据。构建、夹具、App、真实交互和发布的证据分别记录。

### 3.5 代码审查清单

关注变更是否符合当前产品要求与算法语义，设置和调用是否一致，公共接口的单位和坐标是否明确，跨线程数据是否安全，以及是否使用私有API。验证与实际变更相匹配，并记录证据及适用范围。

## 历史版本

P1至P7任务、旧接口契约、长决策表、特定物理方案和旧命令保留在[2026-11-16原字节副本](handoff/entry-history-20261116/docs/development-guide.md)，原始标题、锚点及行范围见[迁移表](../data/indexes/document-history-map.json)。历史尝试可从[查询入口](../data/indexes/experiment-history.md)定位；历史记录的验证和阶段状态按原版本解释。
