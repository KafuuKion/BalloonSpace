# 2.x红控提速轨（2026-09-26）

## 状态与边界

- 任务标识：P3-RED-SPEED-20260926。工作分支`codex/v2-red-speed-2026-09-26`，基点main`3fd72b1`，独立worktree`.claude/worktrees/v2-red-speed-2026-09-26`。
- 本轨只改红控runner及其调查证据。全量316项旧跑法P3-HOLD-RED由编排者后台执行，运行中的日志不能当完整基线。本轨不启动全量旧加新跑法。
- 现有316项基线位于hold分支`488bad3`，测试源与登记表必须在同一commit上比对。此worktree基于main，登记表当前304项；短验证只证明runner在指定样本上可用，不代表316项全量验收。

## 原始输入与盘点

- 源登记表：`../phase3-integration-bfd-2026-09-24/math/red-registry.tsv`，变异补丁同目录`red-*.diff`；原runner为`../phase3-p3h-retreat-2026-09-25/math/run-math.sh`，hold版本在hold worktree的`phase3-p3h-hold-2026-09-25/math/run-math.sh`。
- `math/analyze_registry.py`逐项把补丁应用到当前源码，按变异后源码的SHA-256与击杀门盘点；逐项结果在`data/registry-inventory.tsv`。304/304补丁可重放。变异目标分布：World.swift 241、Kernel.swift 41、WorldGas.swift 13、P3ContactMath.swift 4、P3RetreatController.swift 3、WorldTests.swift 2。登记击杀门数量分布：1门235项、2门43项、3门9项，其余17项超过3门。
- `R96`与`RB48`的变异后World.swift完全相同，但击杀集分别是`G8`与`BM14`。没有同时满足「变异相同且击杀集相同」的条目，所以本次不退役这两项。
- 登记表没有描述水内容物或液体水的故障项。P3-E2已取消；环境介质为水的P3-E1仍在范围内。本次没有可按Q77明确退役的登记项。退役清单为空，登记表不作无依据改动；316项表在hold合入后需再跑同一盘点。

## 新runner

`math/red_runner.py`的`legacy`模式保留全门运行与「全部登记门变红」的旧判定；`fast`模式只运行登记击杀门，按顺序逐门执行，首个失败即停。每项记录补丁目标、编译秒数、运行秒数、观察到的首个失败门与判定。`fast`模式先把未改源码编译成对象文件，再只编译本项变异文件并链接，以减少12,314行WorldTests及其他未改文件反复编译。两个模式均把临时二进制写入`--output`，把原始文本日志和计时表复制到`--evidence`。

runner不会改变产品源码或登记表。每个变异仍在独立目录应用原补丁；WorldTests变异保留与旧runner相同的夹具相对路径。多线程`--jobs`默认4，但同机有另一条全量红控时，可用1以避免两个4路编译同时争用16GB内存。

## 定向实测

旧模式在`3fd72b1`上定向运行`R2`：编译308.334秒、全部146门运行309.261秒、合计617.599秒，登记的`W6`变红，旧判定`ok`。原始日志和计时表存`data/pilot-legacy-R2/`。新模式同项仍在运行；因此还不能给出提速比。处理脚本是`math/summarize_timings.py`。若对象复用因Swift编译边界失败，将保留可用的「只跑登记门且首败即停」模式，并记录失败原文，不把未验方案说成已通过。

## 316项验收安排

待hold分支旧基线日志写完并确认为316条`| ok`后，在同一`488bad3`源码和登记表上跑新模式。脚本可通过`--prototype`指向hold worktree，无需把本分支改到hold。新跑法完整结束后，用`math/compare_full.py`核对旧日志与新`timings.tsv`的316个编号和判定；只要commit、数量或判定不符就退出非零。

可复制命令（新全量，预计超过1小时，由编排者或需求方调度；不能与旧全量共用scratch）：

```bash
python3 ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-red-speed-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/red_runner.py --mode fast --prototype ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3h-hold-2026-09-25/data/investigations/rehaul-2026-09/behavior-prototype --output /private/tmp/balloon-P3-RED-SPEED-20260926 --evidence ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-red-speed-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/full-fast-P3-RED-SPEED-20260926 --jobs 4
```

可复制命令（在新全量完成后比较316项）：

```bash
python3 ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-red-speed-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/compare_full.py --legacy-log ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3h-hold-2026-09-25/data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3h-hold-2026-09-25/math/full-red-P3-HOLD-RED-20260926-004458.log --legacy-commit 488bad3 --fast-output /private/tmp/balloon-P3-RED-SPEED-20260926 --expected-count 316
```

结果边界：全量验收未完成前，不把提速和判定一致性称作已验收；目标是同一commit上的316项判定完全相同，并且实测墙钟至少减少一半。
