# P3-E1与F2死区合批短门（2026-09-26）

本目录记录在main已合入P3-H和P3-E1后，将Q78/F2相对目标速度死区合入时的短门。基点为`096ccb8`；候选分支为`codex/v2-p3h-f2-deadzone-2026-09-26`的`f61fdf9`。F2默认阈值0.04m/s，标定细节和不弹开判据见`../phase3-p3h-f2-deadzone-2026-09-26/README.md`。合并冲突仅发生在统一红控的生成补丁、登记和重生工具，World与WorldTests自动合并。用合并后的源码重新生成330份补丁，登记表保留P3-E1的RE1至RE16并新增F2的RH35；重生汇总为13个手工补丁、225个直接匹配、23个重锚，完整生成记录见统一红控目录的`regen-status.log`。

短门使用同一合并源码和`swiftc -O -warnings-as-errors`编出的WorldTests。`math/hd7-hd8.log`显示HD7/HD8 2/2通过：round到95%高度0.4833s，最高点抬升1.09mm，1.5s末水平偏移27.4mm，分别满足恢复上限0.52s及水平偏移上限30mm。`math/e4-e5.log`显示P3-E1水环境终端上浮及变质量动量、账本门E4/E5 2/2通过。`math/hd8-zero-deadzone.log`是在同一个二进制上设`WORLD_HOLD_DEADZONE_SPEED=0`的反例，HD8按预期失败，恢复时间回到0.6083s；它是预期阴性对照，不代表默认构建的门失败。

RH35将默认死区改回0的定向红控按登记应由HD8检出；其合批结果见`math/red-RH35.log`。其它受影响红控RH23至RH34、P3-E1余下受影响门、四档完整WorldTests和统一330项全量红控按需求方2026-09-26指示延到通知后，不能把P3-H旧版316项通过记录外推到此次合批。若后续出现不弹开或回归失败，按F2证据README重标定，必要时恢复原hold。
