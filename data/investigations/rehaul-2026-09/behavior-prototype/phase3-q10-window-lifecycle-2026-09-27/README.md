# Q10窗口生命周期保守信号，2026-09-27

## 范围与结论

本检查点从`201c6f5`建立独立worktree，只实现能够按公开窗口ID核对的断链。`WindowTracker`原本只调用`CGWindowListCopyWindowInfo(.optionOnScreenOnly)`，其快照缺口无法判断窗口是关闭、最小化还是切到其他Space。现在，曾经追踪过的ID从可见列表消失时，额外查询`.optionAll`。该ID仍在完整列表中，快照不发断链信号，2.x既有路径保留橡皮筋并停止施力；该ID从完整列表消失，快照发`removedWindowIDs`，1.x与2.x按窗口ID只删除相应橡皮筋。完整列表查询在新缺口当帧触发，已有离屏ID以最多2Hz复查；查询失败或返回空表时不宣告移除。

`ObstacleSnapshot.removedWindowIDs`是一次性事件。`AppDelegate`在锁内累积到下一个物理帧，避免追踪采样覆盖未消费的事件，冻结期间也保留。`WindowFrameInterpolator`透传。2.x场景在不足一个物理子步时保存事件，到实际提交的子步才删除连接；删除记入连接切换能量账，其他窗口连接仍在，后续同ID出现不复活已删除连接。七份Package与原型世界源码镜像校验通过。

## 证据与未达项

- Apple文档定义[`.optionOnScreenOnly`](https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optiononscreenonly)只列当前在屏幕上的窗口；[`.optionAll`](https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optionall)同时列在屏幕上和离屏窗口。实现只从当前用户会话的完整列表判断窗口对象是否仍可查询。
- Apple提供[`kAXMinimizedAttribute`](https://developer.apple.com/documentation/applicationservices/kaxminimizedattribute)和[最小化通知](https://developer.apple.com/documentation/applicationservices/kaxwindowminiaturizednotification)。现有代码没有公开且可靠的AX窗口元素到CGWindowID映射；同一应用多个窗口时，按进程、标题或矩形推断会断错连接。因此，若最小化后的窗口仍在`.optionAll`，本检查点会保留失活连接，Q10的「最小化即解除」仍未达到。若系统从完整列表移除该窗口，当前路径会断开，但不能把这种行为当作macOS14+的保证。
- 本检查点没有实机切Space/最小化矩阵、没有验证完整列表查询在各macOS版本上的窗口保留行为，也没有测量这条增量查询的真实CPU成本。2.x正常App仍以1.x为权威，2.x只走现有候选路由。上述事项进入产品验收前仍需验证。

## 短门

命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-spm-cache swift test --disable-sandbox --filter 'WindowTrackerLayoutTests|WindowFrameInterpolationTests/testWindowRemovalSignal|FixedSceneFrameTests/testConfirmedWindowRemoval|FixedSceneFrameTests/testWindowBandKeepsStableIdentity|AttachmentTests/testConfirmedWindowRemoval'`

原始日志：`math/q10-short-gates.log`。判据覆盖：完整列表在场/不在场/查询失败、插值事件透传、1.x离屏保留与确认移除、2.x失活恢复、2.x延迟子步只移除指定窗口连接并防止同ID复活。未跑全量套件。
