# 菜单栏图标缺失的系统身份与显示证据复核

日期：2026-10-01。系统版本macOS26.5.1来自需求方和主线本轮记录。结论：仍未确定图标缺失根因；可以明确排除「因为未见2.x允许条目，所以2.x未登记」这一推断，也不能用AppKit按钮窗口的负y或编号证明实际菜单栏图标位于屏外。当前应先取得持续存活的正式Release实例及人工可见性反馈，再区分菜单栏空间、启动选择与系统条目身份。

本次只读取项目源码、已有诊断资料、Apple资料和Launch Services自身登记。未改Source/Tests，未编译或运行Swift/App，未做物理性能任务，未注册、注销或重置系统数据，未操作菜单栏允许开关，未请求其他应用权限。新证据另行保存，原审查与诊断文件保持原样。

## 运行时证据能证明什么

[statusbar-state.json](statusbar-state.json)和[launchservices-statusbar-state.json](launchservices-statusbar-state.json)都记录NSStatusItem、button和image存在，`itemVisible=true`、`imageValid=true`、`imageTemplate=true`，`MenuBarIcon`为18×18点。它们支持「取图和状态项创建成功」，不能证明系统最终呈现成功。Apple明确说明，菜单栏空间不足时`isVisible`仍可为true；因此该属性不是实际显示的验收指标。[Apple：NSStatusItem.isVisible](https://developer.apple.com/documentation/appkit/nsstatusitem/isvisible)

两份记录的`button.window.windowNumber`均为4294967296，frame分别为(x0,y-20,width34,height22)和(x0,y-3,width34,height22)。Apple文档说明`NSWindow.windowNumber`是应用内window device编号，并非WindowServer全局window number；`CGWindowID`则是UInt32。4294967296=2^32，比CGWindowID最大值4294967295大1。这些值不能直接拿去与CGWindow列表关联；若截为32位会得到0，而SDK把0定义为kCGNullWindowID。[Apple：NSWindow.windowNumber](https://developer.apple.com/documentation/appkit/nswindow/windownumber?language=objc)、[Apple：CGWindowID](https://developer.apple.com/documentation/coregraphics/cgwindowid)

按钮窗口可能只是本地布局或系统托管呈现的代理对象，这是解释现有数值的假设，不是已查证的macOS26合同。没有找到Apple公开资料保证这里的frame可用于定位最终状态栏图标。现有CG探针按BalloonSpace自身PID筛选，它只能证明该时刻筛到哪些自身窗口，不能排除系统宿主或不同呈现路径；在尚未证明按钮窗口与实际呈现对象对应前，不能把「自身CG列表没有状态栏窗口」解释为图标一定没显示。对代理解释也不能反向声称「这些值一定正常，所以图标已显示」。

[diagnostic-app-exit-evidence.json](diagnostic-app-exit-evidence.json)记录PID49574和64232都在`___chkstk_darwin`/`World.advanceSegment`调用路径崩溃。PID64232的崩溃时间为10:32:30+0800，对应`launchservices-state-execution.json`启动02:32:25UTC后约5秒，所以35秒观察窗口大部分时间没有该App。直接启动与正常open都出现崩溃，不能用这轮比较认定Launch Services导致或修复图标缺失。它们也不是用户所测build6正式Release持续存活时的显示证据。当前正式Release人工观察应单独留档，不能以debug诊断替代。

## 登记、包名与重复身份

新增[只读查询结果](readonly-launchservices-query-result.json)记录沙盒外`lsregister -dump`返回0、stderr为空，取得16条包含`dev.kion.balloonspace`的登记，仅保存本项目条目：[原始登记](readonly-launchservices-owned-records.txt)、[字段摘要](readonly-launchservices-owned-summary.json)。查询脚本在[readonly-launchservices-query.py](readonly-launchservices-query.py)，没有执行登记、注销或重置。旧[launchservices-app-records.txt](launchservices-app-records.txt)只有1字节空行，保留历史，不能从中推出未登记。

16条登记由此前15个项目App加独立诊断包组成。`build/BalloonSpace-2.1.0.app`已登记：identifier为dev.kion.balloonspace、version为6、displayVersion为2.1.0，原始条目没有launch-disabled标记。因此2.x在Launch Services中存在，这是本次明确的新事实。1.2.2与Dev条目的version为16，且也没有该标记；部分旧build副本有launch-disabled标记，但该内部标记没有在本次找到公开的菜单栏许可语义，不能将其解释为用户拒绝图标。

[packaged-app-identities.json](packaged-app-identities.json)显示15个包均使用相同CFBundleIdentifier和CFBundleName，均未设CFBundleDisplayName，文件夹名含版本号。`scripts/build_app.sh`只改变包目录名称，Dev变体也复制同一Info.plist，没有建立不同应用身份。需求方看到允许列表里「BalloonSpace-1.2.2」且已开启，这是真实人工反馈；但Apple的允许列表说明只承诺应用名对应显示开关，未公布按bundleID、签名、路径或缓存名称聚合条目的规则。旧名称可能代表共享身份或旧登记选择，这是待验证假设，不能断言2.x需要独立条目，也不能断言现有已开启条目一定对所有副本有效。[Apple：菜单栏设置](https://support.apple.com/en-gb/guide/mac-help/mchlad96d366/mac)

Apple当前NSWorkspace接口允许同bundleID返回多个应用URL，并将适合启动的候选排在前面。历史Launch Services指南对默认文档/URL应用选择描述了CFBundleVersion比较，并明确保留以后改变规则的权利。这里旧1.2.2的16高于2.x的6，确实值得核对默认身份查找到底返回哪个路径；但不能把旧默认应用规则直接套成macOS26允许列表算法，不能未经实际查询就认定旧版抢占。版本化文件夹名不构成独立身份，按bundleID查找也不等于指定本轮包路径。[Apple：NSWorkspace候选URL](https://developer.apple.com/documentation/appkit/nsworkspace/urlsforapplications(withbundleidentifier:))、[Apple：Launch Services历史指南](https://developer.apple.com/library/archive/documentation/Carbon/Conceptual/LaunchServicesConcepts/LSCConcepts/LSCConcepts.html)

同bundleID也不自动证明只能运行一个进程，Apple有明确创建新实例的启动配置。本项目自身却共用`Application Support/BalloonSpace/control.sock`和持久化目录，IPC启动会移除已有套接字路径。故诊断仍应保持一个确知路径的实例，避免IPC响应来自另一副本；这里是项目自身资源归属约束，不是菜单栏图标根因。[Apple：新实例配置](https://developer.apple.com/documentation/appkit/nsworkspace/openconfiguration/createsnewapplicationinstance)

## 源码与启动历史边界

当前`main.swift`先设regular；普通启动通过`applyAppearanceSettings()`按showDockIcon/设置窗口状态切换regular或accessory，已有运行时值1对应accessory。状态项在启动中强引用保存，显式isVisible=true，设置变更按showMenuBarIcon赋值。未找到资源释放分支把statusItem清空或调用removeStatusItem；语言变更会重建状态项。没有设置autosaveName，但Apple说明未指定时系统会自动选择名称，因而「没写autosaveName」不能等同于没有持久状态。[Apple：autosaveName](https://developer.apple.com/documentation/appkit/nsstatusitem/autosavename-swift.property)

`scripts/run_app.sh`直接运行确定路径的Contents/MacOS/BalloonSpace，不经过正常Launch Services打开。历史记录也有`open -a`版本化包路径的启动。此前独立诊断的`open -n -a`已核对实际PID命令来自指定诊断包，排除了那一次open实际启动旧包的可能；但其迅速崩溃使后续视觉比较失效。这些路径差异仅建立未来比较口径，不能认定直接exec天然导致图标不登记。

9/29历史记录中的现象是图标存在但点击无响应，同时IPC挂起，记录关联WindowTracker锁问题。本次用户报告是连接可用而图标看不到；两者证据不同，不能把旧死锁直接搬作当前原因。本轮也不重新进行线程采样。

## 最小可验证假设

|待验证假设|最小观察|支持或削弱条件|
|---|---|---|
|debug崩溃使此次观察无效，正式Release是否仍缺图标尚需独立确认|只用明确包路径的正式Release，记录实际PID、二进制路径/摘要、BuildInfo、图标检查时是否存活及一次可响应的自身IPC，再取得人工反馈|检查时已退出则不能评价图标；持续存活仍缺失才建立正式Release复现。当前崩溃资料只解释debug观察失效|
|空间不足或菜单栏遮挡使状态项已创建却未呈现|同一持续存活Release和相同设置下，由人工比较可用菜单栏空间不同的前台状态；不改变全局允许开关，不读取其他App内容|空间增大时出现支持空间假设；没有改变可用空间或只读取auxiliaryTopRightArea不能证伪。现有750点区域是可用区域上限，不是已占用宽度|
|旧允许列表名称与共享bundle身份或默认候选选择有关|未来在允许的自身诊断入口仅查询NSWorkspace对dev.kion.balloonspace的排序URL与默认URL，记录当前Bundle.main路径、ID、版本及statusItem.autosaveName；与已归档16条登记对照|默认URL指向1.2.2/Dev支持身份选择需要核对，但仍不证明当前指定Release图标被禁；当前2.x路径已登记削弱完全未登记假设|
|本地按钮窗口只是代理，frame不代表最终图标位置|未来单次记录自身button/window的类名及自身可访问的状态栏可访问性对象信息，并与人工可见性同时留档；不申请其他应用权限|正式Release图标可见但仍是同类负y/大编号，则直接否定以这些值判屏外；只有类名或无CG同PID条目不足以证明代理实现|

以上均是验证设计，本次没有执行App实验。暂不建议改bundleID、提高build号、手动register/unregister、清偏好或重置Control Centre，因为现有证据尚不能把它们对应到根因；这些操作会同时改变身份或系统状态，妨碍区分原因。主线准备的右键设置入口和reopen打开设置可以恢复用户访问能力，应单独验收，不能据此宣称菜单栏图标已修复。

后续仅改变正式包副本build6→17的身份试验评估见[readonly-build17-experiment-assessment.md](readonly-build17-experiment-assessment.md)，其中明确对照、签名与退出后登记残留的解释限制。本文件前述暂不建议直接提高build号是对修复结论的限制，不代表已有证据证明独立试验无价值。

Apple主来源和短原文在[apple-primary-sources-readonly.json](apple-primary-sources-readonly.json)。本次读取的代码片段和摘要在[readonly-identity-code-evidence/](readonly-identity-code-evidence/)及[清单](readonly-identity-code-manifest.json)，对应处理脚本为[prepare-readonly-identity-evidence.py](prepare-readonly-identity-evidence.py)。Apple macOS27 beta论坛条目虽有状态项问题，但版本不匹配，未作为macOS26.5.1根因证据。
