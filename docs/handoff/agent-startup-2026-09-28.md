# 2026-09-28 14:58交接

把本文件交给下一个agent。工作树`~/Documents/Dev/BalloonSpace`，分支`codex/v2-c2-g-integration-2026-09-27`。接手时以`git log -1`为准。本文件描述的事实在提交`75d8c52`之后写入。提交仅本地、指定路径、禁止push。删除文件时移到项目内`__deprecated`。不要检查其他进程。至少1小时的跑数不要轮询，把一行命令交给需求方。agent不查询额度。

不要阅读本文件旧版里「仍在跑」「不要打断」「结束前不要提交」的句子。那些任务已经结束。`docs/handoff/cursor-startup-2026-09-28.md`的任务清单也已过时。

## 当前状态

没有正在跑的Q82循环，也没有正在跑的红控。可以提交。

Q82任务`Q82-SEED-DETAIL-CYCLE-CONSTRAINTS-20260928`已结束。旧黏性、子步1、已提交起点回退打开、notes。放气第2359段失败，原因`seedTriangleInfeasible`。种子搜索13轮，约束12条，挡板`constraints`。12条全部是`body:0/0`，事件分数从0.11651829180816121到0.9558095963908625。这是同一只球上的自身接触，不是窗口，也不是地面。限制体0，限制三角351，可行比例0.8049591348850652。回退要求种子约束为空，所以没有执行，也没有检查已提交起点在段末是否合法。Q82默认关闭。这不是LF12。日志`data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-notes-seed-detail-constraints-progress.log`。

红控任务`P3-RED-FULL-CURRENT-20260928`已结束。`fast`、4路、`--resume`，源码commit `770b5e8`，续跑墙钟2951.4秒。活动项337，命中301。35项`World.swift`补丁不能应用到当前原型，观察值`runner-error`，不是物理回归。编号是R4、R6、R7、R10、R11、R13、R15、R18、R34、R39、R41、R42、R43、R44、R46、R56、R57、R58、R88、R94、RF3、RA12、RA15、RC9、RC18、RD5、RD7、RD32、RD38、RX6、RX7、RN4、RH3、RH10、RH25。RA21补丁能应用，登记门HD2没有变红，观察值`no-kill:HD2`。RZ1到RZ4没有补丁文件，未选入。证据`data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/full-fast-current-20260928/run-summary.json`。不要把301/337写成全量通过。

N4盖板路径已经收口：抬回后重新准入，再按30mm靠近后接触力恢复，没有再次冻结。F4仍为0。成功段会把连续冻结计数清零。不要改24段阈值，不要用同一盖板日程再证一次。

结口三角短门已在`75d8c52`。默认`knotProtectedCap`下，真实round的结口进入对方颈部会被拒绝，结口对结口仍合法，CCD在端点之前检出。1/1、0.204秒。`connect`不走这层掩码，`bindForever`才走。G的阻尼0.9、激活长度1mm、贴住阻尼0.9仍是暂用值。

正式门不动：ω过渡宽度0.5；0.025只是Q82研发警戒；LF3逐顶点0.02；LF12账本5%；Q82默认关闭；N4自动入口关闭；F4阈值24。不要放宽「种子约束必须为空才回退」。不要改`packaging/Info.plist`，不要构建`build/BalloonSpace-2.0.0.app`。2.x还不是App的正常权威循环。没有真实App的`balloonctl ping`电源采样。

工作区里不要提交这两份不完整日志：`math/n4-aligned-20mm-4frame-xctest.log`、`math/n4-freeze-count-compile-short.log`。

## 接下来只做这一项

不要重跑24秒Q82循环。不要重锚那35份补丁。不要改回退条件。

用已经提交的失败行和`q82-notes-seed-detail-constraints-vertices.json`，说明限制三角351在notes网格上的三个顶点，以及这12条`body:0/0`自身接触约束各自约束的是哪条边、哪个点。写进`PROJECT_STATUS.md`顶部和产品集成README顶部，然后停止。没有这段说明之前，不要提出新的回退方案，也不要开始bunny、LF12或性能长跑。

若三角或约束对不上现有日志，停下来把对不上的字段写清楚，不要另开长测试。
