# 29b328d全量数学red结果复核

日期：2026-09-30。只读核对red metadata、逐项结果、RC24修正记录与单项结果；未运行测试或构建。

## 全量结果与时间口径

全量选择集合为337项，检查点为`29b328d4752a0ce45612cebabebc313b83a7267f`。原`run-summary.json`记录335项ok，另有RA21的`no-kill:HD2`和RC24的`compile-error`，因此原始337项记录不能写成全通过。`timings.tsv`有337行，335行ok、2行非ok；两个非ok分别为RA21与RC24。`progress.jsonl`因停止续跑出现339条记录，含RA21和RC24的重复历史行，不能按进度行数当作用例数。

续跑阶段metadata记录运行并发8、构建并发8、PROCESS_SLOTS=9，时间08:08:24.871至08:26:09.811 UTC，`runner_wall_s=1064.938`。该耗时只属于resume阶段；同一337项任务此前已有4路构建阶段并在199条记录处中断。因此1064.938秒不得称作整轮墙钟。中断及快照见`red-parallelism-resume-interruption.json`和`before-8-build-*`。

## 输入身份与RC24合并

全量metadata、RC24修正单项metadata和合并summary的commit均为29b328d。13项`source_sha256`及registry SHA在原全量与合并summary间一致；合并summary记录仅1份故障补丁差异，即RC24从旧SHA `2614444e…c7210b`改为修正SHA `e31e70b1…9d6b3d9`。保留的原补丁在[rc24-before-sleep-reference.diff](rc24-before-sleep-reference.diff)，修正说明与补丁分别见[rc24-correction-review.md](rc24-correction-review.md)及[rc24-correction.diff](rc24-correction.diff)。原337项全量日志保持335/337，不回写覆盖。

RC24使用`rc24-corrected-20260930-29b328d`独立单项fast/base-from运行，summary为selected=1、ok=1，`runner_wall_s=55.405`；逐项记录为compile=54.472秒、run=0.817秒、观察门C2、无fallback。其source哈希及registry SHA与原全量一致，base来自原29b328d基线对象，没有input drift。合并summary按原335项ok加修正后的RC24单项ok，得到336/337；唯一未达为RA21 `no-kill:HD2`。这是一份合并证据，不是一次性337/337全绿，也不把RA21算作命中。

## RY3与RY10 fallback核对

RY3及RY10登记门均为W69。优化变异二进制对应的`run-W69.log`为空，没有单门`RESULT`行；按`red_runner.py:199-213`的既有判据，fast模式只有缺少`RESULT passed=… failed=… total=1`时才走`fallback="gates"`，并经`compile_call`限于`BUILD_SLOTS`完整编译后重跑同一登记门。两项最终记录均为`observed=W69`、`fallback=gates`、`status=ok`。`run-W69-fallback.log`实际各含一条`FAIL W69…`及`RESULT passed=0 failed=1 total=1`，这是登记门命中，不是fallback编译错误或空结果。故这两项fallback符合既有流程并有实际门命中证据。

逐项原始证据位于`full-fast-20260930-29b328d/RY3/`与`RY10/`，汇总位于该目录`timings.tsv`、`metadata.json`、`run-summary.json`；合并计数与哈希见`full-red-current-summary.json`。当前另有完整`test_fast.sh --slow`运行，须以其最终日志单独核验；本复核不替代该产品回归结果。
