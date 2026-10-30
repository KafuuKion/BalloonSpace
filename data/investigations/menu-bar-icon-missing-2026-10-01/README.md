# 菜单栏图标消失检查

## 2026-10-15 离屏复查

本轮后续收到用户直接复现：`build/`下五个包都在气球可见时缺少菜单栏图标。四个当前存在的包共用`dev.kion.balloonspace` bundle ID、相同菜单图资源和逐revision相同的状态项创建/图像方法。历史ControlCenter对同ID host 的 blocked 记录是最强共享根因线索，但确切规则和本次实例状态未知；没有修改产品/系统，也没有完成当前UI验收。上一版把“日常1.2.1与build22 ID不同”归给用户是来源错误，用户已澄清那来自父会话历史而非其原话。详见[初查](offscreen-diagnostic-2026-10-15/README.md)、[五包补充](offscreen-diagnostic-2026-10-15/FOLLOW-UP-2026-10-15.md)和[证据](offscreen-diagnostic-2026-10-15/FOLLOW-UP-EVIDENCE.json)。

本轮存储清单与逐项收口见[STORAGE-CLOSEOUT.json](offscreen-diagnostic-2026-10-15/STORAGE-CLOSEOUT.json)和[完整只读storage_check结果](offscreen-diagnostic-2026-10-15/STORAGE-CHECK.json)；Google Drive Dot新建文件及fresh readback身份/哈希见[DRIVE-RECEIPT.json](offscreen-diagnostic-2026-10-15/DRIVE-RECEIPT.json)。

2026-10-01菜单栏对照终点：独立应用标识的最小AppKit程序可显示BS及原气球模板图；只改Info.plist中的CFBundleIdentifier为原项目标识后BS不可见。系统允许开关关闭再开启仍无效，显示名仍为1.2.2；同一状态项改固定autosaveName也无效，未将该改动加入产品。精确系统原因未知，继续查仅包含本项目标识的系统日志。四次helper已退出，主App关闭，原设置/世界逐字节未变，NSWorkspace默认仍为正式2.1.0build17。诊断正常启动会保留登记，不能称系统所有状态已恢复。详见`data/menu-bar-icon-missing-2026-10-01/minimal-status-probe/results.md`。

2026-10-01最新状态：HEAD`5621d86`已构建2.1.0build17，16项包核验通过；功能回归394通过、1单屏跳过、0失败，145个必需方法全部通过。7项原生设置入口及身份检查通过，需求方确认「设置可见，图标仍缺失」。NSWorkspace默认路径现已正确指向本轮2.x包，提高构建号只解决旧版选择问题，没有解决菜单栏显示。指定App节能仍未获用户功能验收。App已退出，原设置/世界逐字节恢复，无屏幕共享，本地性能工作继续暂停。详细证据见`data/menu-bar-icon-missing-2026-10-01/build17-native-entries-execution.json`和`build17-user-observation.json`。下方较早的未打包、验证中和旧HEAD段落均为历史状态。

日期：2026-10-01。需求方已通过build6的连接操作，但未看到菜单栏图标，因此未打开设置，未测试指定App节能功能。此前12项原生IPC功能检查只能证明控制逻辑，不能替代这些用户体验验收。

需求方查看系统菜单栏允许列表后反馈：BalloonSpace-1.2.2存在且开启，没有2.x条目。所查看的15份保留产物中，应用标识和应用名称一致。这个观察不能判定1.2.2条目是否涵盖2.x启动，也不能归结为系统开关关闭。

build5和build6的菜单栏PNG完全相同，创建逻辑没有改动，当前用户设置showMenuBarIcon=true。独立诊断读取到NSStatusItem对象、`isVisible=true`、有效模板图与button。这只能说明状态项对象和图片存在，不能确认系统最终把图标绘制在屏幕上；诊断窗口信息也不能当作图标的实际屏幕坐标。因此显示原因仍未确认。

为避免正常Release重编译，最初使用了独立Debug诊断构建。两次Debug探针都在完整启动观察前崩溃，涉及`World.advanceSegment`在Debug编译下的物理线程栈空间限制，因此35秒观察未完成。这不证明Release版本崩溃，也不能作为菜单栏修复证据。原始日志、脚本和失败源码清单保留；详细崩溃报告仅放在被Git与源码导出排除的`local-runtime`。两次运行后`settings.json`和`world.json`均恢复为原始字节，诊断进程已停止。后续原生验证只用Release。

公开资料确认macOS26另有系统菜单栏允许开关，应用没有公开API读取：[Apple DTS说明](https://developer.apple.com/forums/thread/801489)、[Apple系统设置说明](https://support.apple.com/en-gb/guide/mac-help/-mchlad96d366/mac)。只读读取本机ControlCenter偏好未取得本项目对应项，不能代替系统开关的读数。首次lsregister只读dump取得空匹配，尚未证明登记缺失。

工作树已增加只读statusbar诊断IPC、气球右键菜单的设置入口，以及应用reopen时显式打开设置。用户不再必须依赖菜单栏图标访问设置的代码已准备，但尚未完成Release编译与界面验证。菜单栏图标本身仍在排查，不能声称已经修复。单条绳右键断开也已集成，统一验证记录在../rope-and-settings-entry-regression-2026-10-01/。

没有开启屏幕共享、申请其他App权限或采集FPS/性能数据。独立编译目录为.build-menu-status-diagnostic，源码副本在local-builds，过程数据不放build目录。历史运行脚本保留原样。

## 历史输入冷保存（2026-10-14）

`local-builds/diagnostic-source/Resources/AppIcon/AppIcon.psd` 的精确诊断快照已保留在 [历史控制/图稿包](../../archives/residual-historical-controls-20261014/README.md)，当前产品 `Resources/AppIcon/AppIcon.psd` 原件保留。重建这个历史诊断闭包前先恢复快照叶子并核对原SHA；当前产品图稿以后可能变化，不能直接替代冻结输入。原结果范围和当时路径仍作为历史记录。
