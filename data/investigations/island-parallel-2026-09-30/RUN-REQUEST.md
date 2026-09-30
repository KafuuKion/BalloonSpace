# 发布检查执行记录

任务：P3-RED-FULL-20260930-4f2b3e5。

记录时间：2026-09-30T07:21:48.108738+00:00。

目的与输入：在本地检查点4f2b3e5的冻结产品/原型数学源码上，执行337份现存活动故障补丁的登记门。八份镜像逐字节一致；RZ1至RZ4无diff不选入；RA21/HD2维持已接受的已知不命中，不计入通过数。运行8路，编译4路，子进程槽9；高内存构建不与全量慢探针混跑。

重放命令：`VECLIB_MAXIMUM_THREADS=1 python3 data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/red_runner.py --mode fast --output /private/tmp/balloon-red-full-20260930-4f2b3e5 --evidence data/investigations/island-parallel-2026-09-30/full-fast-20260930-4f2b3e5 --jobs 8 --build-jobs 4`。已由主执行者启动；如已存在输出，续跑须加`--resume`，且commit、源码、登记表和补丁哈希必须仍一致。不要同时启动同一任务第二实例。

预计时间约50至65分钟，参考d0fdc82附近同样337项4路编译全量3262.742秒。运行池提高到8路不保证按比例缩短编译主导的总时长；当前源码更大，实际以最终计时为准。

输出：上述evidence目录增量保存metadata、progress.jsonl、timings-partial.tsv和每项原始日志；完成以run-summary.json的commit/起止时间/selected_count/ok_count及timings.tsv的非ok明细共同识别。源码和HEAD在该任务结束前保持不变。检查815项Release的唯一旧合同测试已修改，由49项定向门0失败覆盖；完整慢门在本任务之后通过`scripts/dev/test_fast.sh --slow --workers 8 --build-workers 2`执行。

原始日志和CSV保留生成行尾，不为Git空白检查改写；代码、脚本、文档及plist执行Git空白检查。
