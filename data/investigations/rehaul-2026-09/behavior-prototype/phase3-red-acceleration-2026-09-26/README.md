# 2.x红控提速轨（2026-09-26）

## 状态与边界

- 任务标识：P3-RED-SPEED-20260926。工作分支`codex/v2-red-speed-2026-09-26`，基点main`3fd72b1`，独立worktree`.claude/worktrees/v2-red-speed-2026-09-26`。
- 本轨只改红控runner及其调查证据。全量316项旧跑法P3-HOLD-RED由编排者后台执行，运行中的日志不能当完整基线。本轨不启动全量旧加新跑法。
- 现有316项基线位于hold分支`488bad3`，测试源与登记表必须在同一commit上比对。此worktree基于main，登记表当前304项；短验证只证明runner在指定样本上可用，不代表316项全量验收。

## 原始输入与盘点

- 源登记表：`../phase3-integration-bfd-2026-09-24/math/red-registry.tsv`，变异补丁同目录`red-*.diff`；原runner为`../phase3-p3h-retreat-2026-09-25/math/run-math.sh`，hold版本在hold worktree的`phase3-p3h-hold-2026-09-25/math/run-math.sh`。
- `math/analyze_registry.py`逐项把补丁应用到源码，按变异后源码的SHA-256与击杀门盘点。main的304/304补丁可重放，逐项结果在`data/registry-inventory.tsv`：World.swift 241、Kernel.swift 41、WorldGas.swift 13、P3ContactMath.swift 4、P3RetreatController.swift 3、WorldTests.swift 2；1门235项、2门43项、3门9项。hold分支的316/316补丁也可重放，只读结果在`data/registry-inventory-hold-316.tsv`：World.swift 253、其余目标不变；1门247项、2门42项、3门9项。
- `R96`与`RB48`的变异后World.swift完全相同，但击杀集分别是`G8`与`BM14`。没有同时满足「变异相同且击杀集相同」的条目，所以本次不退役这两项。
- Q77退役复核纠正了初次盘点的漏项：旧脚本只查「水内容物」「液体水」等词，漏掉三个故障描述中的单独「液体」，也没有按GS14唯一击杀门追到两个语义等价项。当前304项登记表有5项标`【退役Q77】`并写明原因，默认跑法选299项；补丁与历史GS14门都保留，`--only <编号>`或`--include-retired`可回放。316项的hold历史登记表仍按原样保留，用`--include-retired`跑同提交完整对照。没有变异与击杀集同时重复的项。P3-E2已取消；环境介质为水的P3-E1仍在范围内。

|退役编号|原因|
|---|---|
|RD26|非零液体体积的充盈映射不属于2.0.0水内容物范围|
|RD27|非零液体体积的气量斜坡目标不属于2.0.0范围|
|RD28|液体质量项不属于2.0.0范围|
|RD29|无液体时`standardGasGoal == standardMoles`，故障只在非零液体体积时可见|
|RD37|与RD29同一液体条件，限于按住充气路径|

RD30虽也由GS14检出，但还由干球GS7检出，保持active。复核处理脚本`math/audit_q77_retirements.py`，供需求方过目的逐行清单和原始输出在`data/q77-retired-controls.tsv`、`data/q77-retirement-audit.log`。这里的退役针对红控排程，不删除原代码的历史液体夹具或补丁；2.0.0产品菜单的水内容物另由P3-J去掉。

## 新runner

`math/red_runner.py`的`legacy`模式保留全门运行与「全部登记门变红」的旧判定；`gates`模式仍按原法编译，但只运行登记门并首败即停；`fast`模式再复用未改源码的对象文件。每项记录补丁目标、编译秒数、运行秒数、观察到的首个失败门与判定。`fast`模式先把源码编译成对象文件，再只编译本项变异文件并链接，以减少12,314行WorldTests及其他未改文件反复编译。测试二进制写入`--output`，原始文本日志和计时表复制到`--evidence`。

runner不会改变产品源码或登记表。每个变异仍在独立目录应用原补丁；WorldTests变异保留与旧runner相同的夹具相对路径。`--jobs`为1到4，默认4；同机有另一条全量红控时可用1。每项结束即更新`progress.jsonl`、`timings-partial.tsv`并复制该项原始日志到`--evidence`；中断后以同一输入和`--resume`继续，runner核对commit、源码、登记表与补丁SHA-256。完整结束写`run-summary.json`，包括一次基线编译在内的墙钟秒数。源码或补丁在运行中变化则判本次无效。

## 定向实测

旧模式在`3fd72b1`上定向运行`R2`：编译308.334秒、全部146门运行309.261秒、合计617.599秒，登记的`W6`变红，旧判定`ok`。新模式在证据文件检查点`a3c8a5d`上运行同一`R2`，两提交之间prototype源码没有变化：一次基线对象编译235.626秒，变异文件单独编译加链接124.427秒，仅运行`W6`耗时0.676秒，变异项合计125.176秒，判定`ok`。两份`FAIL W6`原文完全相同。单项连一次基线编译为360.802秒，较旧模式减少41.6%；基线对象可供后续项复用，`R2`本项编译加运行较旧模式减少79.7%。这不是316项全量耗时结论。原始日志和计时表存`data/pilot-legacy-R2/`与`data/pilot-fast-R2/`，处理脚本是`math/summarize_timings.py`。

复用同一批基线对象再验证两个不同补丁目标：`RH1`改`P3RetreatController.swift`，变异编译加链接82.898秒、登记门`HD1 HD6`中首门`HD1`运行1.690秒即变红，判定`ok`；`RF6`改`WorldTests.swift`，编译加链接214.608秒、`W54`运行1.197秒变红，判定`ok`。WorldTests补丁使用镜像夹具路径，原始日志和计时表在`data/pilot-fast-extra/`。这两项只验证新runner的其他编译边界，没有同commit的旧模式计时对照。

短测`--base-from`曾把基线R2的`selected`误写入RH1、RF6、RH4的metadata；变异执行与逐项日志不受影响。原metadata未改写，修复和受影响范围见`data/pilot-metadata-correction.md`。修复后的三类补丁验证另存`data/pilot-fast-finaltargets/`。

修复后复用同一批基线对象，`R79`改`Kernel.swift`，编译加链接95.162秒、`W48`运行0.498秒变红；`R93`改`P3ContactMath.swift`，2.691加0.480秒、`G1`变红；`RD12`改`WorldGas.swift`，3.000加0.511秒、`GS10`变红。三项均`ok`；`data/pilot-fast-finaltargets/`含正确的任务metadata、逐项`progress.jsonl`、完整`timings.tsv`与`run-summary.json`。对同一路径执行`--resume`得到「already complete: 3 controls」，没有重新编译。连同R2、RH1、RF6，当前登记表的六种补丁目标都至少有一项定向通过；这仍不构成316项判定或总耗时验收。

## 316项验收安排

待hold分支旧基线日志写完并确认为316条`| ok`后，在同一`488bad3`源码和登记表上跑新模式。脚本可通过`--prototype`指向hold worktree，无需把本分支改到hold。新跑法完整结束后，用`math/compare_full.py`核对旧日志与新`timings.tsv`的316个编号和判定；只要commit、数量或判定不符就退出非零。另记录旧全量的真实墙钟秒数，给比较脚本加`--legacy-wall-seconds`，与新`run-summary.json`中的含基线编译总墙钟比较；没有旧秒数时速度验收仍未完成。

可复制命令（新全量，预计超过1小时，由编排者或需求方调度；不能与旧全量共用scratch）：

```bash
python3 ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-red-speed-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/red_runner.py --mode fast --prototype ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3h-hold-2026-09-25/data/investigations/rehaul-2026-09/behavior-prototype --output /private/tmp/balloon-P3-RED-SPEED-20260926 --evidence ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-red-speed-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/full-fast-P3-RED-SPEED-20260926 --include-retired --jobs 4
```

可复制命令（在新全量完成后比较316项）：

```bash
python3 ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-red-speed-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/compare_full.py --legacy-log ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3h-hold-2026-09-25/data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3h-hold-2026-09-25/math/full-red-P3-HOLD-RED-20260926-004458.log --legacy-commit 488bad3 --fast-output /private/tmp/balloon-P3-RED-SPEED-20260926 --expected-count 316
```

结果边界：全量验收未完成前，不把提速和判定一致性称作已验收；目标是同一commit上的316项判定完全相同，并且实测墙钟至少减少一半。
