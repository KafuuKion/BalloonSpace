# 当前界面验收准备 v6

日期：2026-10-01。只读核对交接、源码和既有验收入口；未启动GUI、未编译、未运行测试，未改生产源码或测试。EDR和菜单栏排查维持挂起。本记录不代表目检已完成。

## 建议的可执行验收范围

在可安全占用BalloonSpace实例时，可做一次人工目检：打开「图案配置」设置页；检查编辑页排版、数值输入与选择、缩放/旋转、实时预览和颜色入口；通过「气球配置」中的图案跳转入口及菜单栏「图案配置…」入口检查导航；在已有气球右键菜单核对图案子菜单、勾选反馈、随机换组和无图案；对配置作一处可识别变更，保存后关闭并重开设置确认值及预览一致。然后用同一颜色和材质观察round、treble、notes在放气、标准、高拉伸状态下的球皮透明度及材质自然度。记录实际所见和用户对「越拉伸越透」的判断，不以λ变化或离屏图像单独判通过。

当前代码/决策依据：`Sources/BalloonSpace/SettingsTabs.swift`中的图案编辑页（约792行起）及形状配置跳转（约401行）；`Sources/BalloonSpace/AppDelegate.swift`约1898行和3027行的图案设置入口；`Sources/BalloonSpace/ContextMenuController.swift`约362至402行的球图案菜单；`Sources/BalloonSpace/BalloonRenderer.swift`约463至481行的球皮alpha映射。详见`../source-evidence.md`和`../../../../docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md`。画布拖动已被决策218取代，不列为待验收要求。

## 运行与数据保护证据

- `scripts/build_app.sh dev`提供独立scratch目录`.build-dev`和包名`build/BalloonSpaceDev.app`，原意是避免离屏/基准构建覆盖正式包。脚本注释没有证明它隔离了App数据、IPC或用户目录，且两包代码的设置、存档及图案库位置均落在`~/Library/Application Support/BalloonSpace`。不能据此把dev包当作数据隔离的GUI实例。
- `data/application-energy-ui-2026-10-01/run_ui_fixture.py`是当前可复用的原生界面测试框架参考：校验固定二进制SHA和进程归属，运行期间限时并通过私有stop标记提前收尾，请App自身quit，确认进程退出后逐字节恢复settings.json与world.json。它是build17节能设置夹具，硬编码同一个用户Application Support目录、修改原settings.json、只备份settings/world两个文件，未保护patterns图像目录，也未针对build19/图案编辑器适配。因此不能原样复用于本次图案保存/重开，也不能与用户主App同时运行。
- `Sources/BalloonSpace/SettingsStore.swift`、`WorldPersistence.swift`与`PatternImageLibrary.swift`分别把配置、世界存档和图案文件落到同一固定BalloonSpace支持目录；核对未发现可通过启动参数/环境变量重定向完整存储目录的路径。现有World2Preview参数只用于预览候选，不能证明完整产品App隔离。
- `scripts/build_app.sh`的release变体只在覆盖相同版本包时请求旧实例退出；本次不应调用构建脚本或任何退出入口。现有build19虽已包装，但当前交接记载其未启动；不可由旧build17/18的目检或夹具结果推定build19体验。

## 执行边界与风险

本轮没有执行功能检查，因为明确任务限定禁止启动GUI/编译，而用户主App可能仍在运行；现有夹具还会碰用户共享设置、存档和图案目录。仅仅换用dev包不能解决该冲突。安全执行至少要先确认能独占App运行时段，并为图案库目录及配置/存档都准备可验证的逐字节恢复方案；若需要真正并行隔离，当前查到的代码没有完整数据根目录重定向能力。

完整绳中段力学、动态资产生成/认证、局部唤醒和窗口让位/重建依赖外部性能/物理候选协调，本轮未实现或验证。EDR高光和菜单栏缺失依用户当前决定继续挂起。
