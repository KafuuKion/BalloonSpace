# B17合并后直接回归

构建：SwiftPM debug；机器：Apple M5 MacBook Air、16GB、macOS26.5.1。scratch：`/private/tmp/balloon-b17-merge`。运行两次`test_fast.sh`，分别过滤`OutlineCornerJoinTests`和`SelectionOutlineTests`；B17FrameCostBreakdownTests未设置`BALLOON_B17_GPU_PROBE`，默认跳过。两轮共19项，均通过；每轮第二层无匹配项，实际执行0项。原始日志在本目录。
