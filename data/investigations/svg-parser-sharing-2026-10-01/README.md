# SVG解析共享的执行证据

日期：2026-10-01。实现说明见[共享文档](../../docs/svg-parser-sharing-2026-10-01/README.md)。

Root统一Release构建及Reader测试已完成，15项全部通过，9份冻结轮廓逐点Double位模式一致；与存储、预览及既有静态几何合计38项，0失败/错误/跳过。最终代码包括条件FoundationXML导入，运行输入不变；实际命令、时间、XML和日志见[最终集成执行](../svg-import-preview-2026-10-01/integration-release-v3/execution.json)及[方法覆盖](../svg-import-preview-2026-10-01/integration-release-v3/summary.json)。下面为原冻结和子任务语法检查的历史记录，不代表仍待编译。

## 原parser冻结

首次单路编译原命令：`swiftc -I .build/release/Modules Sources/balloonc/SVGOutline.swift data/svg-parser-sharing-2026-10-01/baseline-tool/main.swift .build/release/BalloonCore.build/*.o -o data/svg-parser-sharing-2026-10-01/baseline-tool/read-original > data/svg-parser-sharing-2026-10-01/baseline-tool/compile.log 2>&1`。实际exit1，默认clang ModuleCache路径在沙盒内不可写，日志保留。

纠正命令：`swiftc -module-cache-path data/svg-parser-sharing-2026-10-01/baseline-tool/module-cache -I .build/release/Modules Sources/balloonc/SVGOutline.swift data/svg-parser-sharing-2026-10-01/baseline-tool/main.swift .build/release/BalloonCore.build/*.o -o data/svg-parser-sharing-2026-10-01/baseline-tool/read-original > data/svg-parser-sharing-2026-10-01/baseline-tool/compile-with-local-cache.log 2>&1`。实际exit0，没有权限请求。

实际读取命令：`data/svg-parser-sharing-2026-10-01/baseline-tool/read-original data/svg-parser-sharing-2026-10-01/baseline-results balloon-assets/round-ice-front.svg balloon-assets/heart-ice-front.svg balloon-assets/bunny-ice-front.svg balloon-assets/donut-ice-front.svg balloon-assets/treble-ice-front.svg balloon-assets/notes-ice-front.svg balloon-assets/rabbit-cookie-ice-front.svg data/investigations/rehaul-2026-09/behavior-prototype/candidate-tri-state-reference-ssf-2026-09-23/inputs/svg/syn-twohole-ice-front.svg data/investigations/rehaul-2026-09/behavior-prototype/candidate-tri-state-reference-ssf-2026-09-23/inputs/svg/syn-uarm-ice-front.svg > data/svg-parser-sharing-2026-10-01/baseline-results/run.log 2>&1`。实际exit0。

`baseline-results/manifest.json`记录冻结时HEAD、原parserSHA、9份输入SHA及逐点快照SHA。`baseline-tool/SVGOutline-original.swift`是冻结证据，不是第二套运行时解析器。原数据和日志未改写。

## 移动和最终轻量检查

原CLI parser已移动至项目__deprecated目录，唯一活动实现位于BalloonMeshKit。baseline可执行程序和module-cache移动至项目根`.build-svg-parser-sharing-2026-10-01`，该目录被既有.build*规则忽略，不作为Git夹具提交。`relocation-map.json`记录原/新位置，原始日志仍保留原命令。要重建冻结工具，使用归档原parser或证据副本、当前release Core模块/对象和独立module-cache；不要用已共享parser替代旧基线。

语法检查命令：`swiftc -frontend -parse Sources/BalloonMeshKit/SVGOutline.swift Sources/balloonc/main.swift Tests/BalloonMeshKitTests/SVGOutlineReaderTests.swift > data/svg-parser-sharing-2026-10-01/swift-parse-final.log 2>&1`。结果及最终源码摘要见`validation.json`。SwiftPM未构建，15项解析测试未运行，现有CLI没有调用生成器或写出资产，App未启动。

后续由Root统一4路Release构建，再用9路独立测试运行`SVGOutlineReaderTests`以及与首阶段/预览组件相关的定向门。若失败，保留原日志，先检查冻结夹具和真实生产合同，不把旧结果测试放宽为容差通过。
