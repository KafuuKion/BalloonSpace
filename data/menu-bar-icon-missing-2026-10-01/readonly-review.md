# 菜单栏图标缺失的只读核对

## 结论

现有证据不能证明图标缺失的根因。用户反馈是build6连接正常但看不到菜单栏图标，无法由图标进入菜单和设置；节能功能尚未实测，用户提供的设置值为`showMenuBarIcon=true`。仓库的build6包资源、build5包资源及源图标文件都存在，内容SHA-256相同，尺寸分别为18×18和36×36像素。两版相关菜单栏配置代码与资源打包脚本没有变化，现有日志没有记录运行时图像解析结果或`NSStatusItem`可见状态。因而「包里缺图标」不符合目前文件证据，但运行时为何没有可见图标仍未确定。

## 两个包与资源

仓库记录中的build5是`build/BalloonSpace-2.1.0-build5.app`，BuildInfo为revision`372efc0`；build6是`build/BalloonSpace-2.1.0.app`，包检验记录为版本2.1.0、build6、revision`859bb58`。这里按包内元数据标明版本，避免将build6误写为2.0.0。

build5和build6的`Contents/Resources/MenuBarIcon.png`均为389字节，SHA-256为`5943fd1a9a96dd37976c11c18992ce9a6d9bc1ebcdc4217b452f67cc96ea55a5`；`MenuBarIcon@2x.png`均为729字节，SHA-256为`873c04c68149dcb76a29c2afbaa308bb99739b1b7c36af7b78bd1bd369f90880`。`sips`读出的像素尺寸分别是18×18和36×36。两版BuildInfo与Info.plist不同，符合版本号、build号和revision变更；图标资源字节未变。

源文件`Resources/MenuBar/MenuBarIcon.png`与`@2x`的SHA分别与两包资源相同。`scripts/build_app.sh`在源文件存在时将两个PNG复制到bundle的`Contents/Resources/`并按`MenuBarIcon`与`MenuBarIcon@2x`命名；该脚本在372efc0与859bb58的提交内容相同。build6的16项结构验证包含bundle、版本、两个可执行文件、7份mesh和签名检查，没有单独的菜单栏图标断言；本次读取的build6包资源补足了「文件实际存在且字节匹配」这一项，但仍不构成运行时显示验证。

## 启动与取图路径

正常启动中，`applicationDidFinishLaunching`先调用`applyAppearanceSettings()`，之后初始化World和主菜单，再调用`configureStatusItem()`。`applyAppearanceSettings()`读取设置并执行`statusItem?.isVisible = s.showMenuBarIcon`；此时status item尚未创建，因此这次赋值没有对象可改。随后`configureStatusItem()`创建`squareLength`状态栏项，将`isVisible`设为true、把`AppDelegate.statusBarIcon()`结果赋给按钮，并建立菜单。设置更新时，`settingsChanged`会重新应用可见状态；语言变化还会重建status item并再次应用设置。

`statusBarIcon()`先调用`NSImage(named: "MenuBarIcon")`。成功时将图像设为template并调整为18×18点；失败时尝试系统`balloon.fill`符号并设为template、16×16点；只有系统符号也无法取得时才返回nil。代码里没有记录走了哪条分支，也没有检查状态栏按钮、赋值后的图像、可见性或菜单项是否存在。已传入的`showMenuBarIcon=true`与创建时的显式`isVisible=true`意味着当前源码没有明显的「按该设置隐藏图标」路径，但这不足以证明AppKit实际创建、解析并显示了该项目。

从build5到build6，`AppDelegate.swift`整体有其他功能改动，但差异不落在`applicationDidFinishLaunching`中上述初始化顺序、`applyAppearanceSettings()`、`configureStatusItem()`或`statusBarIcon()`的代码段。包内图标资源也与build5相同。因此现有差异不能解释「build6才缺图标」的报告。两个包之间的比较只能排除已检查的包资源差异和这些函数的源码变化，不能排除操作系统状态栏、运行时Bundle查找、用户环境或进程启动路径方面的因素。

## 测试与日志覆盖

`Tests/BalloonSpaceTests/AppIconRenderTests.swift`测试的是应用图标图层渲染和alpha，不是菜单栏`NSStatusItem`。`Tests/BalloonSpaceTests/ContextMenuTests.swift`与其中的`MenuStructureTests`测试右键菜单和共享菜单项结构；D1/D2回归也覆盖了菜单结构，但没有创建`NSStatusItem`、调用`statusBarIcon()`或核对图像是否出现在系统菜单栏。检索现有测试源未发现菜单栏图标专用测试。

build6构建日志、结构验证日志与D1/D2功能回归原始日志中没有`MenuBarIcon`解析分支、图像对象、status item可见性或菜单栏显示结果。它们可以证明构建成功、资源被打入bundle以及相关模型/菜单测试通过，不能证明图标在真实桌面中显示。

## 最小诊断记录

若要区分取图失败与状态栏项创建/可见性问题，一次正常启动只需留存少量本地诊断字段：包版本/build/revision、bundle标识、`showMenuBarIcon`、激活策略；`configureStatusItem()`执行后记录status item与button是否存在、`isVisible`、length、菜单项数量、按钮image是否为nil及image的size/template属性；`statusBarIcon()`记录选择了bundle PNG、系统符号或nil哪条分支，并记录两个PNG在bundle中的存在性和解码尺寸。另在启动收尾后的下一次主线程事件中只读取一次同一组status item可见性和按钮图像状态，用于判断初始化后状态是否改变。只记录资源名和存在性，不记录含用户路径的绝对文件名；不需要序列化用户设置、不读取屏幕内容，也不需要周期轮询。

这些字段只用于定位首个失效环节，不应顺带加入重试、强制恢复或改动用户设置。当前资料仍不足以认定资源解析失败、系统符号不可用、状态栏项创建失败或被其他逻辑隐藏中的任何一个为根因。
