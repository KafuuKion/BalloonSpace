# B17合并后直接回归

构建：SwiftPM debug；机器：Apple M5 MacBook Air、16GB、macOS26.5.1。scratch：`/private/tmp/balloon-b17-merge`。共运行两次`test_fast.sh`，分别过滤`OutlineCornerJoinTests`和`SelectionOutlineTests`；B17FrameCostBreakdownTests未设置`BALLOON_B17_GPU_PROBE`，默认跳过。

第一次执行14项OutlineCornerJoinTests并通过，但完整原始输出后来被第二次test_fast覆盖，只有`outline-corner-execution.txt`中的命令、exit和14项结果回显记录。第二次执行5项SelectionOutlineTests，完整三份日志为`selection-outline-test-fast.log`、`selection-outline-layer1.log`和`selection-outline-layer2.log`。两轮合计19项，0失败；两次第二层均无匹配项，实际执行0项。
