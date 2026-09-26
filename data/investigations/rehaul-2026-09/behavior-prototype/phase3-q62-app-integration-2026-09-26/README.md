# Q62两个旋转设置项App接线（2026-09-26）

本批在决策293的App设置基座上合入`codex/v2-q62-rotation-2026-09-26`，源码无合并冲突。新增「拖移过程中允许气球旋转」和「抓取时允许气球自转」两项独立Bool，出厂与旧配置缺键均默认开启。设置持久化和`settings.get/set`整包命令保留两项，`SettingsStore`传给`PhysicsSettings.handRotationOptions`；旧`WorldCommand.applySettings`载荷缺键可解码并按两项开启处理。设置页包含开关与分组重置，中英日文案已补。

当前App正常运行的是1.x`PhysicsWorld`，两个值尚未影响物理。设置模型的可见性标记保持false，开关在2.x适配层真正调用`World.setHandRotation`并验证移动、抓取行为后才展示。P3-J产品桥已开始接Q62命令，但尚不是完整2.x后端。

合并源码执行`swift test --disable-sandbox --jobs 2 --filter 'SettingsTests|PersistenceAndIPCTests/testLocalizationTablesCoverSameKeys|PersistenceAndIPCTests/testSettingsSurviveIPCEncoding'`，原始编译与测试输出见`targeted-tests.log`。本批不做长时间动态或完整App目检；待2.x后端接线后补行为门。
