# 菜单栏图标消失检查

日期：2026-10-01。需求方已通过build6的连接操作，但未看到菜单栏图标，因此未打开设置，未测试指定App节能功能。此前12项原生IPC功能检查只能证明控制逻辑，不能替代这些用户体验验收。

需求方查看系统菜单栏允许列表后反馈：BalloonSpace-1.2.2存在且开启，没有2.x条目。所有15个已保存App的CFBundleIdentifier均为dev.kion.balloonspace，CFBundleName均为BalloonSpace。尚不能据此判定旧名称条目与2.x启动的系统许可是否一致，也不能归结为系统开关关闭。

build5和build6的菜单栏PNG完全相同，创建逻辑没有改动，当前用户设置showMenuBarIcon=true。独立诊断在启动后读到真实NSStatusItem、isVisible=true、有效18×18模板图MenuBarIcon及button。该信息只能说明对象与图片存在。AppKit的button.window出现windowNumber=4294967296，frame为x0、y-20或-3；不能直接与CGWindow列表对应，不能将这些数值称作实际图标坐标或已证实被刘海隐藏。

为避免正常Release重编译，最初用了独立debug诊断构建。两次诊断PID49574和64232均因World.advanceSegment调试编译时物理线程栈空间不足崩溃，35秒正常启动观察没有完成。原始日志/脚本和失败源码清单保留；详细崩溃报告仅放入被Git与源码导出排除的local-runtime。debug-exit-correction.json明确限制，不能将其写成build6正常Release崩溃或菜单栏修复证据。两次运行均恢复settings.json和world.json原始字节，进程已停止。后续只用Release继续原生验证。

公开资料确认macOS26另有系统菜单栏允许开关，应用没有公开API读取：[Apple DTS说明](https://developer.apple.com/forums/thread/801489)、[Apple系统设置说明](https://support.apple.com/en-gb/guide/mac-help/-mchlad96d366/mac)。只读读取本机ControlCenter偏好未取得本项目对应项，不能代替系统开关的读数。首次lsregister只读dump取得空匹配，尚未证明登记缺失。

工作树已增加只读statusbar诊断IPC、气球右键菜单的设置入口，以及应用reopen时显式打开设置。用户不再必须依赖菜单栏图标访问设置的代码已准备，但尚未完成Release编译与界面验证。菜单栏图标本身仍在排查，不能声称已经修复。单条绳右键断开也已集成，统一验证记录在../rope-and-settings-entry-regression-2026-10-01/。

没有开启屏幕共享、申请其他App权限或采集FPS/性能数据。独立编译目录为.build-menu-status-diagnostic，源码副本在local-builds，过程数据不放build目录。历史运行脚本保留原样。
