# P3-J App侧独立批次（2026-09-26）

## 范围与口径

本批次从main的`1eb982e`独立开展，只涉及2.0.0内容物菜单和App换层绘制。需求方在Q77确认2.0.0暂不做液体水内容物，菜单暂时去掉「液体水」；环境介质为水仍属P3-E1。设计§I要求App的LayerManager同一帧不要在两个表面重复绘制同一只气球。

## 实施

- `MenuStructure.contentGasSpecies`从注册表中的可选内容物过滤`.liquidWater`。右键的「更换气体」「更换充气气体」及菜单栏的「全部更换气体」「全部更换充气气体」共用这一份列表；用户自定义气体继续按注册表显示。Core的气体类型、存档及环境水介质未改。
- `LayerManager`原本默认执行单表面分派，但保留`atomicSurfaceHandover = false`的旧路径，允许同一帧在新旧两个半透明表面绘制同一球和连接线。删除这个回退开关及双表面交接状态，逐球、逐连接线仅放入当前表面。保留已有的「拿到球的表面先提交」排序。
- `ClickFlickerTests`删除旧路径的A/B断言，新增两只气球同帧对向换层且各绘制一次的回归；将生产分派提成可无Metal运行的纯函数，并覆盖反向换层、跨显示器、未注册形状和缺失表面。`ContextMenuTests`核对两个右键内容物菜单都按统一列表显示且没有液体水。设置页的「环境气体类型」继续列出水，符合Q77保留环境介质为水的决定。

## 验证

- `git diff --check`：通过。
- 定向测试命令：`env CLANG_MODULE_CACHE_PATH=/private/tmp/balloonspace-p3j-clang-cache swift test --disable-sandbox --jobs 2 --filter 'BalloonSpaceTests\.(ClickFlickerTests|ContextMenuTests)'`。初次运行因沙盒禁止写默认Clang缓存而在manifest阶段失败，设定上述可写缓存路径后重跑。最终39项执行、0失败，其中5项因无可用Metal设备跳过；新增的无Metal分派测试与32项右键菜单测试均通过。原始输出见`targeted-tests.log`。
- 本批次不跑长时全量测试或产品离屏目检，待需求方通知后与后续World集成批次一起认证。

## 后续P3-J

本批次没有处理裁决16的有界不收敛提交后备档、rabbit-cookie渲染翻转阈值、Q65/Q73/Q62/Q71/NB-I4设置及World集成。上述事项待相关World批次合入后继续；出包仍按总队列最后执行。
