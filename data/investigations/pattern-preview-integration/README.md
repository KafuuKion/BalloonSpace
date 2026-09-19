# B9图案预览接线调查

本调查先只读现有代码并量化，再实施下文的预览接线；全程未启动主应用。调查目标是确认「自定义ColorPicker」与图案预览的实际入口，以及debug构建首次预览约5秒的真实来源。

## 现有入口与连接链

- 设置窗口入口：AppDelegate.openPatternSettings()先调用openSettings()，再把selectedTab设为.patterns。
- 模型资产入口：AppDelegate.openSettings()把meshAssetsByShape写入SettingsModel.meshAssets。
- 页签预览入口：PatternSettingsTab.onAppear调用requestPreviewRender()；形状、配置、预览颜色、图像库、三个渲染标量和画布尺寸变化时也会调用它。
- 实际渲染链：PatternSettingsTab.requestPreviewRender() → PatternRenderPreview.shared.requestRender() → 60ms节流的后台队列 → renderSync() → settled()、BalloonRenderer.register/setPatternImages/setShapeOverlays/render → realPreviewImage → OverlayCanvasNSView。
- ColorPickerBridge的NSColorPanel实际接到颜色配置、图案固定着色和随机候选的「自定颜色」；图案预览本身使用Picker「预览颜色」，只从model.settings.colors选择预设，没有接自定义取色器回写预览色。

## 真实缺口

1. 预览没有自定义颜色入口。最小修改范围是Sources/BalloonSpace/SettingsTabs.swift：为预览颜色增加自定义颜色状态和ColorPickerBridge入口，并在构造PatternRenderPreview.Request时使用该颜色。
2. 预览页没有监听model.settings.colors值变化。当前只监听previewColorName和图像库等字段；同名预设的RGB被ColorPickerBridge修改时，预览不会自动重新请求。最小修改仍是SettingsTabs.swift，增加颜色值变化触发，测试覆盖「预设值修改后预览更新」。
3. ColorPickerBridge使用单例且只保存一个handler。当前颜色面板入口是串行的，未发现并发或多面板真实调用场景，不扩展防御层。

## debug首次约5秒的根因和量化

PatternRenderPreview.settled()按形状缓存settledByShape。每个形状第一次请求缓存未命中，创建零重力世界、注册资产、执行240次PhysicsWorld.step，之后才调用Metal离屏渲染；同一形状后续请求复用快照。requestRender另有60ms节流，不能解释秒级延迟。SettingsPreview.run()对名称含pattern的离屏截图固定额外等待8秒，这是截图脚本等待，不是产品预览本身的物理耗时。

现有测试命令：

swift test --disable-sandbox --scratch-path /private/tmp/balloon-b9-build --filter PatternRenderPreviewTests

结果：debug构建26.76秒；测试实际2项、0失败、7.140秒。testRenderMakesConfiguredPatternVisible耗时3.711秒，首次使用round形状；testRenderRespectsPreviewColorChoice耗时3.428秒，首次使用heart形状。两个形状各自都触发一次240帧静置，日志和机器输出保存在pattern-render-preview-tests.log。这与代码中的按形状缓存和240步静置直接对应。

失败时的不同动作：若测试失败在renderForTesting返回nil，先查资产加载、Metal纹理创建或相机对齐；若颜色差异测试失败，查预览颜色是否进入Request及渲染器；若未来新增的「自定义颜色修改后更新」测试失败，只改SettingsTabs.swift的颜色状态与变化触发，不改物理或渲染核心。

## 相关测试

现有相关测试：PatternRenderPreviewTests的2项分别验证图案渲染可见和预览颜色差异；OverlayCanvasRealPreviewTests验证画布收到真管线图片后替换旧线稿路径。缺失测试是PatternSettingsTab层的真实接线：自定义颜色能进入Request、预设RGB变化会重新请求预览。实施时增加这两类最小UI状态测试，或抽出纯状态函数后对其测试，不扩大到全量。

原始日志：[pattern-render-preview-tests.log](pattern-render-preview-tests.log)。

## 本次实施与回归

按最小范围修改`Sources/BalloonSpace/SettingsTabs.swift`：新增只存在于页签状态的`previewCustomColor`，通过现有`ColorPickerBridge`打开系统取色器；自定义值只进入`PatternRenderPreview.Request`，不写回`AppSettings.colors`。预设仍可从菜单选择；新增颜色值变化监听，使同名预设被修改后重新请求预览。新增`PatternSettingsTab.previewColor(custom:name:presets:)`作为当前预览颜色解析入口。

行为级红绿：临时让resolver忽略custom后，真实`PatternRenderPreview.Request`像素判据失败，红测日志为`before-custom-render-red.log`，自定义色与预设蓝色的红蓝均值差为`-202.0056`，未超过`40`门槛。恢复resolver后同一测试通过，耗时2.863秒，日志为`after-custom-render-green.log`。此前的编译红`before-custom-color-test.log`只用于发现缺少入口，不作为行为证据。接线后`PatternCanvasPreviewTests`11项0失败，耗时10.198秒；接线前已通过的预览测试未因本次修改重跑全套。

RGB监听通过代码核对：`PatternSettingsTab`新增`model.settings.colors`变化触发；本次没有为它新增真实宿主窗口测试，因此不把监听行为称为实跑验证。本次未改`PatternRenderPreview.swift`、`BalloonRenderer.swift`、Core或主文档；未调整240步静置和debug慢路径。

补充：选择预设颜色时会清除当前页签的自定义预览色，避免菜单视觉已切换但Request仍优先使用旧自定义值；取色器回写只更新previewCustomColor，用户预设数组保持不变。
