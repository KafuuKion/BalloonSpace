# unified充气轨迹的汇总JSON为什么没有

两次unified运行都是**手动中止**的（理由见README第5.3节与接续点第5条：
每子步3.5到7.6 s、提交率0.01到0.02，再跑下去只是把一个已经退化的状态继续推），
探针的汇总JSON在整只球跑完之后才打印，所以这两份没有产出。
逐帧读数逐帧落盘，完整地在：

- `../trajectory/unified-round-trajectory.csv`（deflated 10帧 + to_normal 30帧 + to_max 2帧）
- `../trajectory/unified-treble-trajectory.csv`（deflated 10帧 + to_normal 23帧）

提交率与拒因按段的聚合写在README第5.3节，是直接从这两份CSV的`committed`与`rejection`列算的。
legacy基线两只球都跑满了70帧，汇总JSON在`trajectory-legacy.json`。
