# 短测metadata更正

`pilot-fast-extra/metadata.json`与`pilot-fast-resume/metadata.json`在`--base-from /private/tmp/balloon-red-speed-fast-R2`时错误地沿用了基线R2的`selected`字段。原因是runner将基线对象的metadata赋给了当前运行metadata的同名局部变量。这个错误只影响metadata的任务列表；各目录中的变异补丁、编译、运行日志和`timings.tsv`均按命令实际选择的RH1、RF6、RH4生成，日志直接记录对应的`HD1`、`W54`、`HD4`失败。原metadata保留为原始输出，不予改写。修复后新增的`pilot-fast-finaltargets/`用于验证metadata、增量存档与续跑。
