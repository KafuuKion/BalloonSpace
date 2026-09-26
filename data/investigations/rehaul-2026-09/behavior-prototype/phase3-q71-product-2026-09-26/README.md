# Q71颈部柔软度产品设置检查点

## 任务与基点

2026-09-26，分支`codex/v2-q71-neck-softness-2026-09-26`，从P3-J产品准备分支`f0bee4e`分出。依据为`docs/requirements-open-questions.md`的Q71、Q74及2026-09-26需求方补充。范围是形状出生默认值、逐球右键覆盖、命令与存档，未接P3-D2b模型。

## 需求方补充口径

每种形状各有一个出生默认颈部柔软度，0到100，缺省50。新球出生时复制该形状当时的默认值，已有球不随以后形状默认值修改而变化。每只具体气球可通过右键菜单设置独立覆盖值；「使用默认值」清除覆盖值，回到该球出生时继承的默认值。两个值均只用于未来的颈部充气时序，标准态和max态参考形状不得受它们影响。

## 实现

- `AppSettings.shapeNeckSoftnessDefault`按形状保存默认值，旧设置缺键回到50，非法值夹到0到100；设置页「气球类型配置」中每种形状各有滑块，经`SettingsStore.physicsSettings`传给世界。
- `PhysicsWorld`在每只气球出生时复制形状默认值到实例。`WorldCommand.setNeckSoftnessOverride`只改指定球，拒绝非有限值，范围夹到0到100；覆盖值为`nil`表示使用该球出生默认值。
- `BalloonSnapshot`同时透传出生默认值和可选覆盖值。世界存档分别保存，老存档缺这两个字段时，出生默认值采用恢复时该形状的当前设置，覆盖值为空。屏幕重配使用同一存档恢复路径，因此也保留两值。
- 右键菜单「颈部柔软度」只针对右键点中的具体气球；多选时不批量修改。滑块和输入框设置覆盖值，「使用默认值」清除它。菜单显示当前产品物理效果待2.0.0模型接入的提示，避免误以为此设置已影响1.x内核。中英日文案已补。

## 验证

原始编译与测试输出：`targeted-tests.log`。命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q71-clang XDG_CACHE_HOME=/private/tmp/balloon-q71-cache swift test --jobs 4 --filter 'ContextMenuTests|PersistenceAndIPCTests/testNeckSoftnessOverrideSurvivesSaveAndRestore|PersistenceAndIPCTests/testOldSavedBalloonHasNoNeckSoftnessOverride|PersistenceAndIPCTests/testShapeNeckSoftnessDefaultIsCopiedAtBirthAndSaved|SettingsTests/testShapeNeckSoftnessDefaultsSaveAndClamp'`。同一工作树编译成功，定向37/37通过，其中原右键菜单33/33。新增门检查多选时只改右键球、恢复默认、两球覆盖值不串、旧存档容缺、形状默认值出生复制及改设置后旧球保持、存档恢复、设置JSON往返与夹范围。

## 边界和下一步

当前产品内核仍是1.x路径，世界只保存和透传Q71数值，尚未把数值传入P3-D2b局部充盈及形状参考；不能宣称充气时序已改变或标准态/max态的动态行为门已过。待P3-D2b确定2.14的κ或β_k机制后，将单球有效值（覆盖值或出生默认值）接到模型，增加两端形状不变及全局柔软度0/100的行为门，再做产品预览。长时间测试按需求方本阶段指示推迟。
