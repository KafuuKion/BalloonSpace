# 图案编辑与实时背景模糊复核证据

复核基线：`5621d86ab84daa4de6357b1df440e40b59c2c19a`，2026-10-01。只读代码与资料审查；未启动App、编译、测试、申请屏幕录制权限或修改生产文件。

## 图案编辑

- `Sources/BalloonSpace/SettingsView.swift`第102至106行将「图案配置」作为设置页签；`Sources/BalloonSpace/SettingsTabs.swift`第401至403行在气球配置提供跳转按钮，跳转后按形状选中。`PatternSettingsTab`第821、842行可见其说明及跳转接收逻辑。当前代码足以证明有入口，不证明用户能发现或实际操作顺畅。
- `Sources/BalloonSpace/SettingsTabs.swift`第882至900行将当前形状、配置、预览色、图像和画布尺寸组成请求，并以所选形状过滤异步回调。`Sources/BalloonSpace/PatternRenderPreview.swift`实现节流离屏Metal预览。`Tests/BalloonSpaceTests/PatternCanvasPreviewTests.swift`覆盖画布图案像素、尺寸/位置/旋转/透明度/着色变化与轮廓裁切；这些测试不覆盖真实App窗口布局或用户编辑手感。
- 决策顺序复核：`PROJECT_STATUS.md`第880行将需求方2026-09-18第16条记录为「右侧定位点（十字手柄）遮挡图案且没有实际作用，只保留图案本身」，这是「原话的要点」摘要，未明确写出保留或取消拖动。随后决策218见`docs/development-guide.md`第881行，明确采用「删`drawHandles`，画布不再支持拖拽（与真管线节流冲突）」。因此`docs/pattern-overlay-design.md`§6.2-6.3的拖动设计已被更新决策取代，当前不把无画布拖动列为产品缺口。此次曾按早期设计做候选，但主任务决定遵守决策218并撤回；不得集成候选。
- 当前事实：`OverlayCanvasView.swift`事件实现无位置拖动；`SettingsTabs.swift`位置由属性面板数值控件编辑。这与更新后的决策218一致。`pattern-settings-ui-fixes/README.md`第198行把画布拖拽手感列为当时未验项目，是验收状态记录，不推翻后来明确的决策218。
- `data/investigations/pattern-ui-round-2/README.md`第8节记录的是离屏截图，不是真实设置窗口；`pattern-batch-5/README.md`记录旧阶段环境限制，后续第二轮已加入离屏真管线预览，但从未替代真实App验收。旧截图：`data/investigations/pattern-ui-round-2/after/settings-patterns-min.png`等，证据只适用于当时离屏画面。现有`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md`据此正确保留真实窗口排版、菜单可发现性、画布交互、预览与保存后重开的目检。
- 本次未发现能证明保存/重开链路缺失的代码依据；已有批次4持久化记录与当前实现存在。缺的是目标版本完整交互的验收记录，不据此声称保存故障。

## 实时背景模糊

当前公开官方文档结论及URL见`apple-official-sources.md`。`NSVisualEffectView`的behind-window明确读窗口后方桌面/其它窗口，`maskImage`的alpha遮罩效果范围；没有公开连续数值模糊半径，也没有保色比例或帧延迟承诺。它不能兑现「半径可调」这一明确需求。

`CALayer.backgroundFilters`可作用于layer后方内容，Core Image高斯模糊滤镜可调半径；Apple文档说后方内容通常来自superlayer，未承诺从本项目独立透明窗口读取其它App桌面并稳定刷新。该路线尚不能据文档保证每只气球的跨窗口背景、轮廓mask、颜色保留和性能。

ScreenCaptureKit可捕获显示器/App/窗口并提供图像帧，但Apple要求屏幕录制权限。用户明确禁止申请，因此不作为当前实现方案。Liquid Glass公开配置没有数值半径，不能以系统样式替代半径要求。性能数据、实际刷新、保色和系统效果与Metal球体的叠加行为均未知。

## 证据边界

- 事实：来自当前HEAD源码、测试、既有handoff/调查记录和Apple Developer页面。
- 建议：暂停实时模糊实现；要继续须先降低需求（接受系统定义的不可调强度/颜色），或授权以后评估具备录屏授权的自有捕获方案。本任务不做该授权判断，也不申请权限。
- 推测：`NSVisualEffectView`背窗mask可能是最便宜的系统样例路线，但不能解决已明确的数值半径，不应将其称为需求实现。
