# BalloonSpace菜单栏图标自行排查指南

日期：2026-10-01

## 当前结论

菜单栏图标问题暂时挂起，尚未解决。当前正式候选为2.1.0build17，设置入口可见，菜单栏图标仍缺失。用户手动启动1.2.1也没有看到图标。系统菜单栏宿主ControlCenter曾把正式进程的状态项放入阻止列表，但系统日志没有给出具体原因。系统允许开关已开关复核，同一项目标识的最小状态项也试过更换保存名称，均未恢复显示。旧路径复测同样不可见。请把下面步骤视为低风险的自行排查，不保证修复。

本指南不要求收集其他App日志、开启屏幕共享、安装工具或调整系统安全设置。

## 第一步：先保住用户数据并退出旧版本

1. 退出所有已打开的BalloonSpace版本，包括1.2.1、1.2.2、2.0.x、2.1.x和开发副本。可从Dock图标菜单选择「退出」，或在应用菜单中选择「退出BalloonSpace」。若这些入口不可用，可在Activity Monitor中找到BalloonSpace并选择「退出」。确认所有BalloonSpace进程均已结束，只有窗口关闭不代表应用已退出。
2. 不要删除或移动用户数据。项目使用的设置和世界文件是`~/Library/Application Support/BalloonSpace/settings.json`与`~/Library/Application Support/BalloonSpace/world.json`。若文件存在，先在Finder中复制到桌面新建的`BalloonSpace备份-日期`文件夹；不要覆盖已有备份。
3. Finder打开项目的`build`目录，只启动`BalloonSpace-2.1.0.app`。本次记录的最新包是2.1.0build17，revision`5621d86`。若你手头的包版本、构建号不同，先记下实际版本，不要把旧副本改名成最新版。

## 第二步：确认系统开关并只做一次重新启动

1. 打开苹果菜单 >「系统设置」>「菜单栏」。在「允许在菜单栏中显示」区域找到BalloonSpace，确认开关为开启。最近一次反馈中的系统条目名称已变成「BalloonSpace-2.1.0」，开关仍开启，图标仍缺失；不同时间可能显示缓存的旧名称「BalloonSpace-1.2.2」，请记录当时实际名称。Apple公开UI资料只说明应用条目旁的显示开关，没有提供删除单个应用条目的步骤；目前无法按已核验的公开UI指引删除这条旧entry。不要假设存在单条删除按钮，也不要点「重置控制中心」。
2. 完全退出BalloonSpace，再从上一步指定的2.1.0.app启动一次。观察菜单栏右侧是否出现图标，并记下启动包版本、系统条目显示名称、开关状态和结果。
3. 若仍不可见，停止重复切换开关或反复启动。此前同类开关切换没有恢复图标。

## 第三步（可选）：仅在你明确想整理旧应用登记时使用

这一步不是已验证的修复方法。Launch Services的`lsregister -u`用于注销指定应用路径的Launch Services登记。它不保证删除「允许在菜单栏中显示」列表中的许可记录，也不保证修复ControlCenter阻止状态。先确认BalloonSpace已退出，并确认以下真实旧路径仍是你希望停用的副本：

- `~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.1.app`
- `~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.2.app`

不要对2.1.0正式候选或未知路径运行注销命令。每次只注销一个旧副本，之后从Finder确认该App仍在原处且未被删除。可复制下面一条命令单独执行：

```sh
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u '~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.2.app'
```

如果这条命令没有输出，这不代表菜单栏许可已删除。若要处理1.2.1，确认它仍存在后再单独执行：

```sh
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u '~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.1.app'
```

恢复Launch Services登记时，应用包必须仍在上面的原路径。可以用Apple公开的LSRegisterURL接口登记指定应用；本机`lsregister`帮助也说明传入应用路径会执行登记。直接复制以下命令即可重新登记对应副本：

```sh
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister '~/Documents/Dev/BalloonSpace/build/BalloonSpace-1.2.2.app'
```

恢复1.2.1时，将命令中的路径替换为上面列出的1.2.1完整路径。重新登记只恢复该应用的Launch Services登记请求，不保证恢复或改变菜单栏许可状态。若不确定是否应做这一步，跳过即可。

不要删除Launch Services数据库、重置Control Center偏好、关闭SIP或系统权限，也不要改应用Bundle ID。

## 结果记录

| 项目 | 记录 |
| --- | --- |
| 测试日期与时间 |  |
| 实际启动包完整路径 |  |
| 应用版本与build号 |  |
| 菜单栏设置中的条目名称 |  |
| 「允许在菜单栏中显示」是否开启 |  |
| 启动前是否退出所有BalloonSpace副本 |  |
| 启动后图标是否可见 |  |
| 是否执行可选注销，具体路径 |  |
| 是否执行重新登记，具体路径 |  |
| 其他直接观察到的现象 |  |

把这张表和你看到的结果发回本对话即可。无需提供其他App的系统日志或整机诊断包。

## 资料与核验记录

Apple系统设置说明：[Change Menu Bar settings on Mac](https://support.apple.com/en-gb/guide/mac-help/-mchlad96d366/mac)，说明菜单栏设置中的「Allow in the Menu Bar」条目用于选择应用是否显示在菜单栏中，并列出「Reset Control Centre」作为整体重置选项，没有记载单项删除操作。

Apple开发者文档：[LSRegisterURL](https://developer.apple.com/documentation/coreservices/1446350-lsregisterurl)，说明该接口把指定应用登记到Launch Services数据库，使应用参与文档及URL绑定。它不是菜单栏许可管理接口。

本机只读查看`lsregister -h`确认：`-u`表示注销而非登记，传入应用路径作为操作目标；本指南没有执行注销、登记或任何系统写入。核验细节见`data/menu-bar-user-guide-2026-10-01/verification.md`。

2026-10-14路径迁移：上述原始核验记录现位于[当前证据目录](../../data/investigations/menu-bar-user-guide-2026-10-01/verification.md)；历史操作及结论未更改。
