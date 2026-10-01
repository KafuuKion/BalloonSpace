# 菜单栏自行排查指南核验记录

核验日期：2026-10-01。本记录仅用于教程事实核对，没有执行任何系统写入。

## Apple一级资料

- Apple Support，「Change Menu Bar settings on Mac」：https://support.apple.com/en-gb/guide/mac-help/-mchlad96d366/mac 。官方页面将「Allow in the Menu Bar」描述为应用条目旁的选择开关，并说明「Reset Control Centre」会恢复Control Center原始设置。页面没有提供删除单个应用条目的操作说明；因此目前无法通过已核验的公开UI资料指导删除单条entry。教程只指导确认开关，不声称存在单条删除入口。
- Apple Developer Documentation，「LSRegisterURL」：https://developer.apple.com/documentation/coreservices/1446350-lsregisterurl 。接口作用是将指定App登记到Launch Services数据库，使其成为文档和URL绑定候选项。此接口不管理菜单栏许可。

## 本机只读核对

工具路径：`/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister`

只读帮助调用：`/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -h`

帮助文本确认：参数`-u`表示「unregister instead of register」；可将应用路径传给工具执行注册或注销。帮助文本另有`-delete`选项并要求重启，本指南明确排除该数据库删除操作。未执行`-u`、登记、扫描、清理、删除数据库或重启。

## 项目证据核对

- `data/menu-bar-icon-missing-2026-10-01/readonly-release-build17-blocked-host-evidence-2026-10-01.md`：正式build17设置入口可见且图标缺失；ControlCenter记录host被放入blocked list，但原因未知。
- `data/menu-bar-icon-missing-2026-10-01/readonly-controlcenter-blocked-host-review-2026-10-01.md`：最小helper的项目标识host同样有blocked记录；允许开关和autosaveName尝试均未恢复人工可见性；具体系统规则未知。
- `data/menu-bar-icon-missing-2026-10-01/minimal-status-probe/results-summary.json`：独立标识helper可见，同项目标识helper不可见；切换允许开关后仍不可见；所有helper已退出，设置和world文件字节未变。
- `data/menu-bar-icon-missing-2026-10-01/minimal-status-probe/human-old-path-observation.json`：将同项目标识helper放在旧1.2.2路径运行时人工仍「看不到BS」，旧路径假设未得到支持。
- `data/menu-bar-icon-missing-2026-10-01/packaged-app-identities.json`：1.2.1、1.2.2及多份2.x构建共享Bundle ID `dev.kion.balloonspace`。用户手动启动1.2.1也未看到图标这一事实来自本任务委托给教程作者的最新用户观察。

核实存在的路径（只读）：

- `~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.1.app`
- `~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.2.app`
- `~/Documents/Dev/BalloonSpace/build/BalloonSpace-2.1.0.app`

教程建议的注销/重新登记命令是供用户自行选择的说明，没有自动执行。注销旧路径可能影响Launch Services如何识别或打开该副本，但没有证据证明它会删除菜单栏许可或解除ControlCenter的blocked状态。教程因此说明其用途、局限、精确路径和登记恢复命令。
