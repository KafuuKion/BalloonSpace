# 休眠和Dock变更后的红控补丁重锚

本次只修改6份故障注入diff的应用位置和上下文，没有修改登记表、门、产品源码或prototype源码，也没有执行Swift编译。原diff已分别复制为本目录red-RC13、RC15、RC20、RC22、RY8、RY9-before-sleep-dock-reanchor.diff，供逐项复核。

|补丁|保持的故障含义|新源码表达形式|
|---|---|---|
|RC13：窗口对所有层作用|窗口分支始终返回true，静态折线分支保持原规则|现有Dock跨层或同层条件末尾增加「或true」，保留Dock标记|
|RC15：层级命令立即改已提交层|setLayer除暂存pendingLayers外，直接写已提交layers|保持requestSleepWake，仍只增加直接写层的原故障|
|RC20：移除中的球离开窗口|窗口分支在原正常层级准入条件上额外排除removing|对现有Dock跨层或同层条件整体增加「且非removing」，静态折线分支不变|
|RC22：移除中的球保留折线|静态折线分支始终返回true|只改该分支返回值，窗口及Dock条件不变|
|RY8：手输入旋转设置不刷新已按下输入|删除refreshOrientation循环|保留hands.setRotation与requestSleepWake|
|RY9：边界阻尼参数只校验、不下传Kernel|删除kernels写回bodies的循环|保留校验、局部apply和requestSleepWake|

第一次新预检记录为red-preflight-after-sleep-dock-reanchor.tsv及json，337份现存active补丁均可应用。其后将RC15、RY8、RY9末尾空行上下文缩短为2行，消除git diff --check把补丁内容识别为文件末尾新增空行的提示；故障修改行未变化。最终预检记录为red-preflight-after-sleep-dock-reanchor-final.tsv及json，仍为337份现存active补丁可应用，341个active登记中仅原缺失的RZ1、RZ2、RZ3、RZ4列为missing diff，保持runner原忽略口径。source_changed_during_check为空。git diff --check通过。

本次预检只在冻结临时副本上使用patch --dry-run，不执行故障注入后的数学门，不能据此声称红控已被门检测。正式红控由主线程统一运行。
