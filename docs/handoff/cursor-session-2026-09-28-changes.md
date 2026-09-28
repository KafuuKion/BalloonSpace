# 2026-09-28 Cursor会话改动清单

这份清单给把BalloonSpace 2.x交给本会话的那个agent。范围是`5fcea6a`之后、`c6a08ad`到`0be4585`，外加写入本文件的提交。分支`codex/v2-c2-g-integration-2026-09-27`。没有push。正式门没有改：ω 0.5、LF3 0.02、LF12 5%、Q82默认关闭、N4自动入口关闭、F4阈值24、空约束才允许种子回退。没有改`packaging/Info.plist`，没有出`build/BalloonSpace-2.0.0.app`。

当前下一步仍以`docs/handoff/agent-startup-2026-09-28.md`里「从这里到2.0.0出包」为准。本文件只说明这轮做了什么。

## 结论

Q82旧黏性、回退打开的notes 24秒循环在放气第2359段失败。12条种子约束全是同一只球的自身接触`body:0/0`。点编号和边端点没有写入日志。限制三角351的顶点是394、41、407。回退没有执行。

N4盖板路径上，F3之后会重新准入，继续靠近会恢复接触力。F4没有累到24段。

红控`fast` 4路续跑301/337命中。35份补丁不能应用。RA21的变异进了二进制，HD2仍然`PASS`且`splits=0`。

## 源码改动

`Sources/BalloonWorld2/Kernel.swift`：种子失败时记下达到最小可行比例的材料三角。

`Sources/BalloonWorld2/World.swift`：失败记录增加种子轮数、约束、可行比例、限制三角和回退挡板。挡板取值仍是`disabled`、`noLocalFill`、`groupedSeed`、`constraints`、`committedStartIllegal`。空约束回退条件没有放宽。

`Sources/BalloonWorld2/World2FixedScene.swift`：帧上增加`finalConsecutiveFreezeCount`、`admittedWindowCount`、`windowPairReading`。读的是段末`pairAdmitted`和`pairBlock`，不是接触法向。

`Sources/BalloonSpace/AppDelegate.swift`、`IPCCommands.swift`：`balloonctl ping`增加`powerLevel`、`powerExplanation`、`displayLinkPaused`。没有启动App，没有绕过节能。

`Tests/BalloonWorld2Tests/N4RealRoundStressDiagnosticTests.swift`：盖板布局、地面、保持时的额外下移、抬回帧、停住帧、重新靠近。环境变量是`P3_N4_LAYOUT`、`P3_N4_GROUND`、`P3_N4_CREEP_MM`、`P3_N4_RETURN_FRAMES`、`P3_N4_SETTLE_FRAMES`、`P3_N4_REAPPROACH_FRAMES`、`P3_N4_REAPPROACH_MM`。

`Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift`：合成三角种子在默认拆段下可以提交；完整循环诊断仍调用不拆段的`advanceSegment`。失败行增加`seedConstraintSummary`。空约束摘要是`none`。

`Tests/BalloonWorld2Tests/SeedDeferralRetryTests.swift`：默认恢复阈值24下，细条夹具连续8段的冻结计数是1,0,0,0,0,0,0,0。

`Tests/BalloonWorld2Tests/KnotNeckSeparationTests.swift`：真实round上，默认`knotProtectedCap`拒绝结口进入对方颈部，结口对结口仍合法，CCD在端点之前检出。1/1、0.204秒。

`Tests/BalloonSpaceTests/PowerGovernorTests.swift`：静止是`idle：allQuiet`，锁屏是`frozen：screenLocked`。

`data/.../phase3-red-acceleration-2026-09-26/math/red_runner.py`：三处。击杀成功时的`exit(1)`不再触发整份重编，只在没有单门`RESULT`行时才回退。登记表里没有diff的项跳过，当前是RZ1到RZ4。计时表字段固定，补丁失败记录补上空的`fallback`，避免第一条失败把后续成功记录写崩。`--jobs`上限仍是4。

## 跑过并已留档的结果

N4：错开双窗浅压不交；等高100mm靠拆段提交且未冻结；等高141.761mm在约1mm正间隙触发F2和暂缓；盖板80mm三帧未到地面；盖板160mm触发一次冻结但帧末连续计数为0；原地保持和继续下压都不累积冻结；抬回后段末几何合法但仍是`deferred`，因为准入只看段起点；再停一帧后两窗重新`admitted`；按30mm靠近后接触回到窗口10和20，没有再次冻结。

Q82：合成无约束翻转可以回退；同一合成步在默认拆段下可以提交，但不能当成正在跑的不拆段循环。需求方开跑的`Q82-SEED-DETAIL-CYCLE-CONSTRAINTS-20260928`已结束，放气第2359段，挡板`constraints`。

红控：`P3-RED-FULL-CURRENT-20260928`第一次约61分钟后因计时表崩溃退出。续跑墙钟2951.4秒，301/337。控制台输出在`data/full-fast-current-20260928/first-run.stdout`和`resume-run.stdout`。

## 没有提交的文件

`math/n4-aligned-20mm-4frame-xctest.log`没有XCTest通过行。`math/n4-freeze-count-compile-short.log`是编译失败。不要把它们当成终点。
