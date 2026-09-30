# 发布检查执行记录

任务：P3-RED-FULL-20260930-4f2b3e5。

记录时间：2026-09-30T07:21:48.108738+00:00。

目的与输入：在本地检查点4f2b3e5的冻结产品/原型数学源码上，执行337份现存活动故障补丁的登记门。八份镜像逐字节一致；RZ1至RZ4无diff不选入；RA21/HD2维持已接受的已知不命中，不计入通过数。运行8路，编译4路，子进程槽9；高内存构建不与全量慢探针混跑。

重放命令：`VECLIB_MAXIMUM_THREADS=1 python3 data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/red_runner.py --mode fast --output /private/tmp/balloon-red-full-20260930-4f2b3e5 --evidence data/investigations/island-parallel-2026-09-30/full-fast-20260930-4f2b3e5 --jobs 8 --build-jobs 4`。已由主执行者启动；如已存在输出，续跑须加`--resume`，且commit、源码、登记表和补丁哈希必须仍一致。不要同时启动同一任务第二实例。

预计时间约50至65分钟，参考d0fdc82附近同样337项4路编译全量3262.742秒。运行池提高到8路不保证按比例缩短编译主导的总时长；当前源码更大，实际以最终计时为准。

输出：上述evidence目录增量保存metadata、progress.jsonl、timings-partial.tsv和每项原始日志；完成以run-summary.json的commit/起止时间/selected_count/ok_count及timings.tsv的非ok明细共同识别。源码和HEAD在该任务结束前保持不变。检查815项Release的唯一旧合同测试已修改，由49项定向门0失败覆盖；完整慢门在本任务之后通过`scripts/dev/test_fast.sh --slow --workers 8 --build-workers 2`执行。

原始日志和CSV保留生成行尾，不为Git空白检查改写；代码、脚本、文档及plist执行Git空白检查。

修正后重启任务：P3-RED-FULL-20260930-29b328d，UTC 2026-09-30T07:30:15.777443+00:00，检查点29b328d。输入和判据同上，旧4f2b3e5任务基线编译失败且完成0项；新命令只把上述output/evidence路径中的4f2b3e5替换为29b328d，仍为--mode fast --jobs8 --build-jobs4。源码和HEAD从本任务开始冻结直到run-summary完成。

## 续跑记录：8路变异构建

2026-09-30 08:07 UTC，按用户要求提高变异构建并发后，停止并确认旧runner树无残留。停止前累计199条记录：197项ok、RA21为已知`no-kill:HD2`、RC24为compile-error；这些是中断点前的结果，不代表整轮完成。中断原因及已核对PID见[中断记录](red-parallelism-resume-interruption.json)；中断前的metadata、progress与timings快照以`before-8-build-*`文件保留，不覆盖。

在同一29b328d检查点、输出目录、evidence目录、选择集合、登记门及判据上续跑，只将构建并发从4改为8，运行并发仍为8，共享子进程槽仍为9。命令为：`VECLIB_MAXIMUM_THREADS=1 python3 data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/red_runner.py --mode fast --output /private/tmp/balloon-red-full-20260930-29b328d --evidence data/investigations/island-parallel-2026-09-30/full-fast-20260930-29b328d --jobs 8 --build-jobs 8 --resume`。续跑阶段记录见[8路resume日志](full-fast-20260930-29b328d-resume-8build-command.log)。resume会沿用先前记录；不能将meta更新后的`build_jobs=8`说成整轮从头以8路构建运行。续跑结束以更新后的run-summary及完整逐项记录为准。

8路变异构建的5时点只读RAM/CPU样本见[资源复核](resource-sample-review.md)及[原始快照](red-resource-sample-8build.json)。样本中8个编译进程RSS合计约1.48至1.87GiB、累计CPU682.0%至781.9%，swapouts在样本窗口无增量；这是短时采样，不是整轮峰值或内存压力结论。
