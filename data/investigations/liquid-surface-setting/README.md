# 水位设置层接线

本次只接AppSettings、设置页、本地化和设置持久化回归，没有修改AppDelegate、BalloonCore或Renderer。`AppDelegate`的现有链路已核对：启动和世界重建通过`effectivePhysicsSettings`创建`PhysicsWorld`，设置变更由`settingsChanged`发送`enqueue([.applySettings(effectivePhysicsSettings)])`。当前Core开关是`PhysicsWorld.liquidSurfacesEnabled`，不属于`PhysicsSettings`，因此应由主代理在该整包设置更新链之外另加同步调用；本次没有代改。

改动：

- `AppSettings.liquidSurfaceVisible`默认`true`，加入自定义缺字段回退解码，未升schema。
- 物理设置页的气量区域增加「显示水位」Toggle，重置设置时同步恢复默认值。
- `Localization.swift`补充英日文案。
- `SettingsTests.testLiquidSurfaceVisibilityDefaultsOnAndSurvivesReload`验证默认开启和写盘重载。

红绿证据使用同一scratch和同一测试命令：

```bash
swift test --disable-sandbox --scratch-path /private/tmp/balloon-a4-settings --filter SettingsTests.testLiquidSurfaceVisibilityDefaultsOnAndSurvivesReload
```

故障注入红检（非旧产品行为）：临时把默认值置为`false`，测试执行1项、1失败，失败为默认值断言，耗时5.146s，见`before-red-external.log`。随后恢复产品默认`true`。

改后绿：执行1项、0失败，测试耗时0.030s，构建耗时7.83s，见`after-green.log`。沙盒内首次尝试因本机clang缓存权限失败，未当作产品失败；最终按同一命令在沙盒外完成红绿运行。

主代理合并时已补齐AppDelegate同步：在既有lock下传递设置选择，物理线程更新Core静态开关；主线程即时更新Renderer。与渲染合并后的12项验证见相邻liquid-surface-rendering目录。
