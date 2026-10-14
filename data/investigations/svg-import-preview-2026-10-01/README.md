# SVG导入预览集成验证

2026-10-01最新覆盖：方向终点允许超出SVG frame，基点与区域继续拒绝留白。integration-release-v4-outward-direction完成4路Release构建与9路40项回归，输入未变；两轮独立baseline原生真实输入检查通过，4份测试草稿和2个child exit0可回溯，见[原生复核](gesture-review-2026-10-01/native-review.json)。复用成功产物，未重复跑物理或性能测试。另两份手势候选未运行且未应用，因为原Canvas实际收到回调。下方为此前集成阶段记录。

2026-10-01最终集成结果：`integration-release-v3`的4路Release构建exit0，9路独立测试38项全部通过，0失败/错误/跳过、无缺失方法，输入未变。方法分布为共享Reader15项（包含9份旧解析结果逐位一致）、预览5项、存储13项和既有静态几何5项。此轮未启动App、未做GUI/Metal或性能测试、未运行物理求解器或真实资产生成认证。脚本为[run_integration_validation.py](run_integration_validation.py)，原始执行和方法集合见[execution.json](integration-release-v3/execution.json)、[summary.json](integration-release-v3/summary.json)及同目录XML/日志。

第一次`integration-release-v1`的构建失败来自负向测试`CGPoint(x: .nan, y: 200)`中CGFloat/Double重载歧义，没有执行测试；原测试、失败日志和分类原样保留，改成`CGFloat.nan`后`integration-release-v2`的38项全部通过。随后给共享Reader补条件FoundationXML导入并做最终v3构建/测试，同样38项通过。不修改数值门或物理实现来迁就测试。

Root补充预览文件入口的有界循环读取，避免单次FileHandle读取短块时截断原SVG；此修正包含在v2/v3。AppSupport和用户存档未访问，测试临时文件移入__deprecated。

新增29条本地化键的生产查询已经实际编译并运行，中文、英文、日文各29/29通过，没有复制查询实现作为测试。见[check_localization.py](check_localization.py)与[localization-validation/execution.json](localization-validation/execution.json)；编译缓存和可执行程序在Git忽略的`.build-svg-import-preview-localization`，data只保存源码及原始结果。

本目录的`localization-keys.json`逐项记录SVG导入预览界面的新增中文原文及英日文映射，供Root做生产字典lookup核对。本批覆盖界面中`L(...)`静态文案，以及预览交互中会通过`L(detail)`显示的固定输入错误。包含动态占位符的选点计数保留原格式参数。

不包含文件路径、UUID、解析器错误或存储完整性错误等诊断细节。当前预览UI没有将`CustomShapeStore`的存储诊断详情作为用户错误经`L(detail)`展示，因此未将这些日志和内部完整性信息加入翻译表。本批没有复制Localization实现或新增镜像测试。

## Storage consolidation (2026-10-14)

This remains the topic home for SVG preview source, runnable validation scripts, and frozen execution receipts. Historical build outputs were cold-preserved after confirming no process held them open: `app-entry-native-readonly/build-v2`, `app-entry-native-flow-v2/build-v2`, and `product-ui-native-preparation/build-v3` through `build-v7`. Each archive passed member SHA-256/mode checks and a full restore test. The original build directories are retained under project-root `__deprecated/storage-consolidation-20261014/svg-import-preview-2026-10-01/`.

Recovery packages: [`storage-consolidation-svg-settings-entry-v2-20261014`](../../archives/storage-consolidation-svg-settings-entry-v2-20261014/README.md), [`storage-consolidation-svg-settings-flow-v2-20261014`](../../archives/storage-consolidation-svg-settings-flow-v2-20261014/README.md), and [`storage-consolidation-cold-payloads-20261014`](../../archives/storage-consolidation-cold-payloads-20261014/README.md). The last package also contains `product-ui-native-preparation/build-v3` through `build-v7`. The matching source scripts and receipts remain here; run the relevant `build_fixture.py` before `run_fixture.py` if rebuilding an app-entry fixture. No archived binary was launched during verification.
