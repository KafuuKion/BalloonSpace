# 指定App节能原生界面验证

日期：2026-10-01。固定候选2.1.0build17，revision`5621d86`，二进制SHA见`execution.json`。主执行者使用已授权的Computer Use操作BalloonSpace自身窗口，只读取辅助功能树，没有截图、屏幕共享、性能采样或新权限。

临时配置仅用于本次测试：一个未运行的虚构目标、保留来源开启、行为为冻结，其他节能触发源关闭，窗口取色关闭。开始前备份原`settings.json`与`world.json`到忽略的`local-runtime/`。执行器结束确认App全部退出，两个原文件逐字节恢复。不要将测试名单写成用户实际偏好。

实际操作和结果：

1. 设置窗口的「解除保留的应用节能」可见，点击后该按钮消失。IPC确认来源保留位为false、功耗为full，见`button-clear-state.json`。
2. 点击「最后一个目标应用退出后自动停用」，辅助功能值变为on；从行为菜单选择「冻结并隐藏」，值随之更新。实际设置读取确认两项保存正确，见`picker-toggle-state.json`。
3. 使用「添加应用…」及系统文件选择器选中当前BalloonSpace包，显示「无法添加此应用」「不能选择BalloonSpace自身。」；关闭提示后名单仍只有原测试目标。
4. 选择项目已拥有的`EnergyTarget.app`，名单新增其bundle identifier。该helper没有启动，因测试目录迁移后尚未登记，显示「找不到此应用，可保留或移除」，但可按identifier保存和移除。此结果不证明所有外部App的显示名解析。
5. 点击第二行「移除」后只剩原测试目标，再移除第一行。最终IPC确认名单为空、保留位false、功耗full，见`final-ui-state.json`。

以上是自动界面操作与程序状态验证，不是需求方主观体验验收。先前12项原生生命周期和独立来源检查保留在`data/d1-d2-product-regression-2026-10-01/native-energy/`，本次没有重复它们，也不以该结果宣布正式发布。

执行入口为`run_ui_fixture.py`，它固定App SHA并拒绝已有BalloonSpace进程，最多保留窗口10分钟，通过仅本次私有stop标记提前结束。`execution.json`记录退出和恢复结果。私有原文件、运行后文件与stop标记不进入源码交付。
