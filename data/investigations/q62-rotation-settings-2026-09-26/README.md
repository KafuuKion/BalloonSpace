# Q62两个旋转设置项：App侧接入检查点（2026-09-26）

基点：`codex/v2-q73-size-2026-09-26`的`e9e05dd`。分支：`codex/v2-q62-rotation-2026-09-26`。本批只改Swift Package的设置与命令数据通路，未合入main、未出包。

## 已接入

- `AppSettings`增加「拖移过程中允许气球旋转」和「抓取时允许气球自转」两个独立Bool，默认均开。旧`settings.json`缺键时按默认值解码；现有`SettingsStore`更新、原子写盘、`settings.get/set`整包JSON路径原样处理这两个键，无需升schemaVersion，因为没有既存值需要改写。
- `SettingsStore.physicsSettings`把两项映射到`PhysicsSettings.handRotationOptions`。新字段是可选容器，缺键的旧`WorldCommand.applySettings`载荷仍可解码，`effectiveHandRotationOptions`把缺键解释为两项都开。当前1.x `PhysicsWorld`接受整包但不消费这两个值。
- 设置界面的「按压与拉扯」分组增加两个开关、分组重置逻辑及英日翻译。`SettingsModel.handRotationControlsAvailable`默认false，因此当前1.x引擎下隐藏无效开关。接入2.x World的适配层必须在启动和设置变更时把两项传给`World.setHandRotation`，确认生效后再把该标记设为true；不能仅把标记改为true就视为接线完成。
- `docs/technical-architecture.md`第5节增加两项到产品参数的映射和当前边界。

## 短门

使用`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q62-clang-cache swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-q62-swiftpm`编译。定向运行`SettingsTests.testQ62RotationChoicesDefaultAndPersistIndependently`及`PersistenceAndIPCTests.testSettingsSurviveIPCEncoding`，2/2通过；前者覆盖旧配置缺键默认值、两项独立取值、磁盘重载、`PhysicsSettings`映射和旧命令载荷解码，后者覆盖`settings.get/set`使用的JSON对象往返。再跑`SettingsTests`全组及`PersistenceAndIPCTests.testLocalizationTablesCoverSameKeys`、`testSettingsSurviveIPCEncoding`，55/55通过。构建时已有其他源码的Swift警告，未以`-warnings-as-errors`作为本批门。

## 待接入与限制

决策284的`HandRotationSettings`和`World.setHandRotation`目前只存在于`data/investigations/rehaul-2026-09/behavior-prototype/World.swift`；App运行时仍是`Sources/BalloonCore/PhysicsWorld.swift`的1.x路径。本批不改变气球的实际旋转，也不声称2.x World已在产品内运行。待P3-J接入2.x引擎时，需要把`HandRotationOptions`转换并发送给`World.setHandRotation`，分别核对移动和抓取时的开关行为，再开放设置界面的两个开关。新增长时间动态门按需求方决定延期。
