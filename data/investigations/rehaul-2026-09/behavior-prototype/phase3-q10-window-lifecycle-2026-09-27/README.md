# Q10窗口生命周期，2026-09-27

## 产品事件

2.x离屏场景把已追踪窗口离开当前屏幕障碍物的原因写成`WindowLifecycleEvent`，再决定球窗连接。关闭和最小化解除该稳定窗口ID的连接，之后同一ID重新出现也不恢复。`retainedOffscreen`表示完整窗口列表仍能查到该ID，但它不在当前屏幕障碍物里。`unconfirmed`表示完整列表这次没查成或得到空表。这两类都保留连接和稳定窗口ID，缺席期间不施力，回到当前屏幕窗口列表后恢复。

同一提交帧的顺序是：同一ID先保留确认等级更高的原因，关闭高于最小化，最小化高于`retainedOffscreen`，后者高于`unconfirmed`。该ID若出现在本帧窗口列表里，这些原因全部取消。解除连接发生在求解器按窗口表压紧索引之前。只有旧的`removedWindowIDs`、没有对应事件时，仍按关闭处理。已经有最小化事件的ID不会被这个旧字段改成关闭。

`WindowTracker`只在完整列表查询成功、结果非空、且该ID不在其中时发出关闭。屏幕列表缺一次席不会变成关闭或最小化。最小化事件的分类函数接受一组已经对应到CGWindowID的确认。当前追踪器始终传入空集，因为辅助功能的最小化通知没有公开接口能对应到CGWindowID。这些通知仍然只触发下一次几何采样。已离屏ID的完整列表最多每0.5秒重查一次，间隔内沿用上一次成功结果。查询失败不沿用旧结果，该帧标成`unconfirmed`。

`AppDelegate`把追踪样本里的事件累积到下一个物理帧，再按当时的窗口列表裁决，避免后到的样本盖掉还没消费的关闭，也避免窗口已经回到列表后仍解除连接。1.x世界和2.x离屏场景读的是同一份裁决后的快照。App权威世界仍是1.x，没有切换。`World2BackendCandidate`未改，它继续原样把快照传进去。

## 本机公开窗口字典

探针脚本`scripts/q10-system-signature-probe.swift`只创建、最小化、还原、移出屏幕并释放本进程的一扇窗口，不切换Space，也不读取其他应用的窗口标题。原始输出是`math/q10-system-signature-probe.log`。

显示时，窗口ID同时在[`.optionOnScreenOnly`](https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optiononscreenonly)和[`.optionAll`](https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optionall)里，`kCGWindowIsOnscreen`为1，alpha为1。最小化后以及`orderOut`之后，它只留在完整列表里，`kCGWindowIsOnscreen`键消失，alpha仍为1，矩形不变。两种状态的公开字段相同。还原后回到屏幕列表。

[`kCGWindowWorkspace`](https://developer.apple.com/documentation/coregraphics/kcgwindowworkspace)在当前SDK里标成macOS10.8起不再支持，编译期不可用。这次会话的245个窗口都没有该键。158个普通层离屏窗口全都没有`kCGWindowIsOnscreen`。探针没有切换Space，所以没有把「切到其他Space」测成另一种字典。公开字段里没有可以把它和最小化分开的键。

释放关闭并且AppKit不再持有该窗口后，5.0秒时ID仍在完整列表，alpha变为0，屏幕键仍然没有。因此「完整列表查不到」在这5秒内不会发生，追踪器不会发出关闭。alpha为0也不当作关闭：同一次会话里有一扇仍在屏幕列表上的窗口alpha为0，不能把透明当成窗口对象消失。进程结束后的另一次计数里，普通层离屏窗口157个，其中alpha为0的是0个。这与刚才那条alpha为0的记录已经不在本次会话里相符，但没有再按同一个窗口ID查询，不能写成进程退出的当帧就一定从完整列表消失。

同一探针里`AXIsProcessTrusted`为false。更早一版还读过自身辅助功能属性，返回-25208，即`kAXErrorNotImplemented`。[`kAXWindowMiniaturizedNotification`](https://developer.apple.com/documentation/applicationservices/kaxwindowminiaturizednotification)是公开通知，但公开的`AXUIElement`接口不能从通知元素取出CGWindowID。按标题、进程或矩形去配对会在同一应用多扇窗口时解除错误连接，本轮没有做。

## 短门

命令：

`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-spm-cache swift test --disable-sandbox --filter 'WindowLifecycleEventTests|WindowLifecycleSceneTests|WindowTrackerLayoutTests/testWindowLifecycleClassification|WindowFrameInterpolationTests/testWindowRemovalSignal|FixedSceneFrameTests/testConfirmedWindowRemoval|FixedSceneFrameTests/testWindowBandKeepsStableIdentity|AttachmentTests/testConfirmedWindowRemoval'`

原始输出从`Build complete`起存在`math/q10-lifecycle-short.log`。XCTest 16/16通过，开始于2026-09-27 16:29:02。Swift Testing运行器没有用例。覆盖：关闭、最小化、完整列表仍在时的离屏、查询失败、返回后恢复或不再恢复、先离屏再最小化、未提交子步里的关闭被下一帧窗口在场取消、同一帧在场优先于关闭且关闭优先于最小化、窗口表压紧后幸存连接仍是原稳定ID、事件穿过帧插值、1.x确认移除。未跑全量套件、全量红控或长时间真实窗口测试。

## 还不能标成Q10完成

最小化没有可靠的CGWindowID来源，追踪器不会发出最小化。进程仍在时，本次释放关闭在5秒内也没有变成「完整列表缺席」。切Space没有在本机实测。因此Q10要求的「关闭或最小化即解除」只在事件已经按窗口ID确认时由2.x场景执行。系统还没确认时按离屏保留连接，不把缺席猜成关闭或最小化。

## 此前检查点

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
