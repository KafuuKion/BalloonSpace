# 当前生产red控制的未修改基线门核对方案

日期：2026-10-01。这里只静态读取隔离`WorldTests.swift`、canonical registry、历史red日志和父任务已链接binary metadata；未启动baseline runner、未编译、未运行测试。

## 入口和筛选行为

当前WorldTests的正常测试表位于`WorldTests.swift:14688-14897`。在`WorldTests.swift:14903-14915`，程序读取环境变量`WORLD_TESTS_ONLY`，以空格拆分成ID集合，再按每条测试显示名的首个词匹配。筛选命中0条时不会抛错或失败，程序会正常退出并输出`RESULT passed=0 failed=0 total=0`。所以只看进程exit code无法证明目标门真的运行。runner必须把目标ID单独作为值传入，每个进程只运行一个门，并严格要求：进程exit code为0、日志只有一条`RESULT passed=1 failed=0 total=1`、有且只有一条以`PASS <完整门ID> `开头的PASS行，并且没有任何FAIL行。ID与后缀之间要求空格，避免`W1`误匹配`W11`。

canonical registry按red runner同样规则剔除`diff重生`含`【退役Q77】`的退休控制，再剔除缺少`red-<编号>.diff`的记录后，有341条active行、337条有diff控制，合并映射到142个唯一门。全部142个门都能在当前非GOLDEN_BASE测试表找到。完整`门ID→控制编号`映射见[baseline-gate-index/baseline-gate-map.tsv](baseline-gate-index/baseline-gate-map.tsv)。RZ1-RZ4因缺diff不进入这337项red控制的门集合。

## runner和复现命令

[run-baseline-registered-gates.py](run-baseline-registered-gates.py)复用已链接、未修改的production baseline binary，默认路径是`build/red-current-2026-10-01-pilot-compat/unmodified-world-tests`，并要求对应的13个`base-objects/*.o`存在。它不调用编译器。默认对142个唯一门逐门启动独立进程，`--jobs 9`，每门超时180秒。可用`--only W8 HD2`限制门集合；未知或未被当前active有diff控制引用的ID会直接拒绝。超时记录为`timeout`，不视为通过。

运行命令如下。输出目录必须是新目录，脚本拒绝复用非空目录；每个完成门追加到`baseline-progress.jsonl`，保存逐门日志、summary及start/end输入hash。如果binary、13个source、WorldTests、registry TSV/diff或13个base object任一hash变化，最终summary将标`input_drift=true`并将结果判为不可用。

```bash
ACCELERATE_NEW_LAPACK=1 python3 data/investigations/red-current-2026-10-01/run-baseline-registered-gates.py \
  --binary build/red-current-2026-10-01-pilot-compat/unmodified-world-tests \
  --base-objects build/red-current-2026-10-01-pilot-compat/base-objects \
  --prototype data/investigations/red-current-2026-10-01/behavior-prototype \
  --tests-source data/investigations/red-current-2026-10-01/behavior-prototype/WorldTests.swift \
  --registry data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math \
  --output data/investigations/red-current-2026-10-01/baseline-all-20261001 \
  --jobs 9 \
  --timeout-seconds 180
```

基线runner仅设置`BALLOON_SPARSE_BACKEND=accelerate`和`VECLIB_MAXIMUM_THREADS=1`，并继承、记录`ACCELERATE_NEW_LAPACK`。上面的调用以父任务已有baseline pilot中记载的值`1`复现相同继承环境，不推断该变量影响。父任务已用该binary将W8与HD2放在一次双门调用里运行，日志为`RESULT passed=2 failed=0 total=2`；独立runner仍会分别执行W8和HD2，以校验单门选择并纳入全体基线hash记录。

## 最长历史运行时间与特殊门

旧red运行中最长单门`run_s`是HD7的63.802秒，来自RH32变异的`full-fast-20260930-29b328d/timings.tsv`；完整记录为`RH32`只选`HD7`，累计编译+运行129.473秒。这个63.802秒是旧源码上的变异门耗时，不是当前未修改baseline的实测，也不是整个142门时长预测。每门180秒超时留有约2.8倍空间，超时仍按未通过处理。

RA21的登记门是HD2。旧RA21变异日志`full-fast-20260930-29b328d/RA21/run-HD2.log`显示`PASS HD2`及`RESULT passed=1 failed=0 total=1`，因此该变异没有击中HD2。必须先确认当前未修改binary的HD2确实通过：若基线HD2失败，则RA21旧`no-kill`不能作为有效杀伤判断；若基线HD2通过，则旧变异仍是no-kill，不能报告为red hit。开发记录中的HD2预期是100滑块下不退避、0次拆分，见`phase3-p3h-retreat-2026-09-25/README.md:56`。

W50也需单独标注解释边界：当前W50按固定历史提交1098087与d17857b做逐位匹配，见`WorldTests.swift:3683-3771`及测试表第14748行。性能优化、梯度渲染及浮点折叠已调整合法数学路径；即使baseline W50失败，也只能说明旧逐位oracle不再适用，不能据此断言当前实现错误。须区分W50历史轨迹哈希与独立数学oracle，不修改生产代码或测试哈希去复原旧workaround。

## 来源

入口行为：freeze中的`WorldTests.swift:14688-14915`。门映射输入：canonical registry TSV及其337个有diff记录。历史最长单门耗时：`data/investigations/island-parallel-2026-09-30/full-fast-20260930-29b328d/timings.tsv`和`RH32/run-HD7.log`。父任务已链接binary的源对象列表见`data/investigations/red-current-2026-10-01/baseline-pilot/link-result.json`。`baseline-pilot/run.log`是W8和HD2同进程的2/2通过证据；逐门strict结果仍待执行。
