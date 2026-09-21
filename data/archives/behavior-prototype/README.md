# 行为原型长期证据

- 原路径：`data/investigations/rehaul-2026-09/behavior-prototype/__deprecated/results-pre-cost-fix-2026-09-21/`与`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/__deprecated/one-anchor-drag/`。
- 停用原因：前者的失败步成本按两个小步计算而低报，后者的单点支撑拖拽不能充分量出局部软弹形变。
- 相关提交：`f668c51`、`4c0c7a2`、`68a557e45deab86b8fcd3fd549d9696a86abd12e`。
- 替代口径：前者采用`data/investigations/rehaul-2026-09/behavior-prototype/results/`的修正成本口径，后者采用`candidate-coupled-material-step/expanded/`的双锚点量具；本目录保留原始结果以追溯判据变化。
