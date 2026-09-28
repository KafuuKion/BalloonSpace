# 2026-09-28接手BalloonSpace 2.x

把本文件整段交给下一个agent。工作树是`~/Documents/Dev/BalloonSpace`，分支`codex/v2-c2-g-integration-2026-09-27`。接手时以`git log -1`、`PROJECT_STATUS.md`顶部和原始日志终点为准，不要沿用更早会话里的「仍在跑」或「下一步」。本文件写入前的状态提交是`3b6a53e`。提交仅本地、指定路径、禁止push。删除文件时移到项目内`__deprecated`。不要检查其他进程。

## 需求方当前定案

2026-09-28 12:28：Q82约束归属循环继续跑完再落档，不要打断。同日12:47起，需求方另外要求在这条循环仍在跑时，查清全量红控为什么吃不满多核，并在当前源码上跑一次`fast`全量。不要展开完整LF12、bunny循环、可见顺序、性能优化、新的24段持续冻结工况、把2.x改成App权威循环、修改`packaging/Info.plist`、构建`build/BalloonSpace-2.0.0.app`。

2026-09-28 12:57红控阶段B：`red_runner.py`不再把登记门的`exit(1)`当成坏二进制。`WorldTests`在击杀成功时打印`RESULT`后执行`exit(1)`。旧判断见`run_code != 0`就整份重编，所以R2在当前原型上compile=180.736秒且`fallback=gates`；改后同一R2复用基线对象，compile=58.13秒，`fallback`为空，仍然`W6`命中。基线对象编译127.758秒。本机16GB，`--jobs`上限保持4，不要开到10。上次全量是2路，再加上这次误重编，墙钟会到数小时，CPU却只有一两核。预计修正后4路全量约70到100分钟，依据是World.swift快速编译约58秒、活动项约300个。输出`/private/tmp/balloon-red-full-current-20260928`，证据`data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/full-fast-current-20260928`。35份补丁应用失败仍算上下文过期，不是物理失败。Q82循环不要动。

2026-09-28 14:54两件长任务都已结束，可以提交。红控续跑墙钟2951.4秒，337项里301项命中。35项补丁不能应用。RA21的HD2没有变红。Q82放气第2359段的12条种子约束全是`body:0/0`，挡板仍是`constraints`，回退没有执行。不要放宽回退条件，不要把这次红控写成全量通过。下一步由需求方决定：是重锚那35份补丁并查RA21，还是把Q82自身接触下的三角不可行另作处理。结口三角短门仍在未提交的`KnotNeckSeparationTests.swift`，应和这两份终点一起提交。

2026-09-28 14:03红控第一次4路运行约61分钟后退出，没有`run-summary.json`。原因是计时表用第一条结果的字段当表头，补丁失败记录没有`fallback`字段，下一条成功记录写入时崩溃。当时只完成R3命中W13，R4是runner-error。已修正`write_timings`并用`--resume`接着跑，仍是`/private/tmp/balloon-red-full-current-20260928`。基线对象还在，不会整份重编。结束前仍然不要提交。

2026-09-28 13:16在红控和Q82都还在跑时，开始了C2里已经有实现、但产品测试没覆盖的一块：默认`knotProtectedCap`下，结口三角不能进入对方的颈部或球身。新增`Tests/BalloonWorld2Tests/KnotNeckSeparationTests.swift`。真实round上，颈根到结口的重叠会被拒绝；结口对结口仍合法；再平移后，端点判定为相交，CCD分数小于1。短门1/1、0.204秒。原始`math/knot-neck-separation-short.log`。这不是App画面验收，也没有改G的阻尼、激活长度或贴住阻尼。橡皮筋连接`connect`不走这条共享气嘴掩码，永久绑定`bindForever`才走。F4的24段和Q82的LF12这次没有开。

上述测试文件和日志还没有提交。红控结束前不要在本仓库做任何提交，包括这份启动说明。runner结束时核对commit，中途提交会让`P3-RED-FULL-CURRENT-20260928`作废。13:16时`progress.jsonl`只有2行，还没有`run-summary.json`。

正式门保持不动：ω过渡宽度0.5；Q82的0.025只是研发警戒，不是正式门；LF3逐顶点0.02；LF12账本5%；Q82产品默认关闭；N4自动入口关闭；F4恢复阈值24以及「成功段把连续冻结计数清零」都不改。已提交起点种子回退仍要求种子约束为空，不要放宽。

数学通过、真实动态通过、真实App画面通过分开判定。离屏提交不是App验收。

## 先读什么

只读这三处，然后按下面的「现在只有一件事」执行：

1. `PROJECT_STATUS.md`最前面的当前摘要。下方旧段落是历史时点。
2. `data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/README.md`顶部。
3. 本文件。

`docs/handoff/cursor-startup-2026-09-28.md`和`docs/handoff/cursor-contingency-2026-09-27.md`里更早的任务清单已经过时。`CLAUDE.md`与`docs/development-guide.md`§2、§2.7仍是仓库规则。预计至少1小时的跑数不要轮询或守着；把命令交给需求方。agent不查询额度。

## 两件长任务已于2026-09-28 14:54结束

红控续跑墙钟2951.4秒，337项命中301。35项补丁不能应用。RA21观察值`no-kill:HD2`。证据`data/full-fast-current-20260928`。不要写成全量通过。

Q82任务`Q82-SEED-DETAIL-CYCLE-CONSTRAINTS-20260928`在放气第2359段失败。12条约束全是`body:0/0`，挡板`constraints`，可行比例0.804959，限制三角351。回退没有执行。日志`math/q82-notes-seed-detail-constraints-{progress,xctest}.log`和同名`vertices.json`。不要再开同一条24秒循环，也不要放宽「约束必须为空才回退」。

下文「正在跑」的句子是开跑时的记录。接手时以本节和`PROJECT_STATUS.md`顶部为准。

## 开跑时的记录

任务`Q82-SEED-DETAIL-CYCLE-CONSTRAINTS-20260928`已由需求方在本机开跑。2026-09-28 12:28进度日志已有`Q82_CYCLE_BEGIN`（旧黏性、子步1、回退打开、notes），还没有`Q82_CYCLE_FAILED`或`Q82_CYCLE_END`。

进度：`data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-notes-seed-detail-constraints-progress.log`

XCTest：同目录`q82-notes-seed-detail-constraints-xctest.log`

顶点：同目录`q82-notes-seed-detail-constraints-vertices.json`

scratch：`/private/tmp/balloon-q82-seed-constraints-20260928`

上次同一循环在放气第2359段失败，墙钟6777.025秒，挡板`constraints`，12条约束的归属没写进那次日志。这次失败行会多一个`seedConstraintSummary=`。预计约2小时。不要打断，不要提交这三份还在增长的文件，不要再开第二条24秒循环。

接手时只读进度日志的终点标记，读一次：

- 若还没有`Q82_CYCLE_FAILED`或`Q82_CYCLE_END`：告诉需求方循环仍在跑。不要轮询，不要启动App，不要改`Sources/BalloonWorld2/World.swift`。然后去看红控，不要停在这里空等。
- 若有`Q82_CYCLE_FAILED`：把`seedConstraintSummary`、`seedRetryBlock`、`seedTriangle`、`seedScale`写入`PROJECT_STATUS.md`顶部和产品集成README顶部，提交进度日志、XCTest日志和顶点json。不要把这次失败记成LF12。不要因摘要内容就放宽回退条件；把归属报告给需求方，由需求方决定下一步。
- 若有`Q82_CYCLE_END`：同样落档，并写明这和上次放气第2359段失败不是同一次运行。仍然不是LF12，除非日志里的账本、偏移和完整24秒终点单独满足已有正式门。不要自行把实验开关改成产品默认。

红控任务`P3-RED-FULL-CURRENT-20260928`使用修正后的`math/red_runner.py --mode fast --jobs 4`。输出`/private/tmp/balloon-red-full-current-20260928`，证据目录`data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/full-fast-current-20260928`。接手时只看一次`run-summary.json`和`progress.jsonl`：

- 有`run-summary.json`：把`ok_count`、`selected_count`、`runner_wall_s`和补丁失败数量写入`PROJECT_STATUS.md`顶部。35个已知不能应用的World.swift补丁不要记成物理回归。证据目录在出现summary之后才提交。
- 没有summary但已有`progress.jsonl`：全量还在跑。不要启动第二条，不要把jobs改到4以上，不要提交证据目录。
- 两个都没有：用下面的命令启动一次，然后不要守着。

`python3 ~/Documents/Dev/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/red_runner.py --mode fast --jobs 4 --output /private/tmp/balloon-red-full-current-20260928 --evidence ~/Documents/Dev/BalloonSpace/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/full-fast-current-20260928`

不要使用`legacy`模式。不要和Q82共用scratch。

## 已经收口、不要重做

N4盖板路径：抬回后窗对在下一段起点重新准入；再按30mm靠近后，采样距离约+0.0017mm，接触回到窗口10和20，没有再次冻结。原始`math/n4-lid-return-settle-{progress,xctest}.log`、`math/n4-lid-reapproach30-{progress,xctest}.log`。接触列表为空只表示没有接触力，不表示没有重新准入。准入只在段起点判断。

F4在这条路径上到不了24段。冻结段之后的成功段会把连续计数清零，F3又会让下一段变得可提交。细条夹具8段计数是1,0,0,0,0,0,0,0。不要改阈值，也不要用同一盖板日程再证一次重接触。

Q82合成网格：无接触约束时，已提交起点回退可以提交。真实notes尾段被`constraints`挡住，回退没有执行，也没有检查已提交起点在段末是否合法。原始`math/q82-notes-seed-detail-cycle-progress.log`。

## 循环落档之后的唯一收口项

真实App的`balloonctl ping`要有一次电源采样：`powerLevel`、`powerExplanation`、`displayLinkPaused`。代码已在，定向短门已过，但没有启动过App，所以还没有真实冻结或暂停样本。启动后若看起来停住，先记录`PowerGovernor`的理由和`CADisplayLink`是否暂停。不要绕过节能策略。不要在上面的Q82循环还没有终点时启动App。

这一项做完后停止，向需求方汇报，等待新的定案。不要接着做2.0.0出包或其余高难任务。

## 工作区里不要收进提交的文件

`docs/handoff/cursor-startup-2026-09-28.md`在本提示词之前已有未提交措辞，若其中只有红控耗时和subagent一句，可以随本提示词的指向说明一起提交。下面两份不是终点，不要提交：`math/n4-aligned-20mm-4frame-xctest.log`（没有XCTest通过行）、`math/n4-freeze-count-compile-short.log`（编译失败）。Q82三份`q82-notes-seed-detail-constraints-*`只在出现终点标记后提交。
