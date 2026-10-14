# D1与D2首轮测试记录独立复核

复核结论：9个新增测试源文件中按`XCTestCase`类及其extension归属解析出的123个测试方法，均能与两阶段XML逐项匹配并通过；新增方法没有失败或跳过。总测试为316项，其中315通过、1项因单屏环境跳过、0失败。串行XML是从原始串行日志生成的派生记录，因为SwiftPM没有生成runner请求的`serial.xml`。

## 证据与复算

运行目录为`data/d1-d2-product-regression-2026-10-01/runs/initial/`。运行HEAD为`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`。`execution.json`记录当时runner SHA-256为`899613f7d7aec829599b605b445bbb2237ec1cb40b2c80d5718f8918212fe452`，其副本位于`__deprecated/d1-d2-regression-runner-initial-serial-xml-2026-10-01/root_run_features.py`，SHA与记录相符。执行器记录Release测试构建exit 0、耗时235.247秒；随后并行阶段使用`--skip-build`与9 workers，exit 0、耗时6.801秒，`parallel.xml`有229个testcase，229通过、0跳过、0失败；串行阶段也使用`--skip-build`，exit 0、耗时10.261秒，原始`serial.log`报告87项、1项跳过、0失败。之后由`verify_existing_run.py`调用`serial_xctest_log.py`，从逐项started/terminal日志生成`serial-derived.xml`；解析器校验开始与结束记录一一对应、顺序一致，并与最终`Executed 87 tests, with 1 test skipped and 0 failures`汇总相符。两阶段共316项，315通过、1跳过、0失败。

唯一跳过项是`BalloonSpaceTests.VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`。原始日志说明此用例需要原点不在(0,0)的第二块屏幕；当前单屏环境下两种坐标解释重合。它与D1/D2新增方法无关。

运行器捕获的输入快照为290个文件；`source-hashes-before.json`与`source-hashes-after.json`逐字节相同，执行记录也标记`inputs_unchanged=true`。之后的打包元数据核对记录显示，测试后仅`packaging/Info.plist`从build5改为build6，其余289个输入未变；这项版本元数据变化不属于原测试输入。`parallel.xml`、`serial-derived.xml`均无failure/error节点；123个必需方法与skip记录交集为空。可复查原始文件SHA-256：`parallel.xml`为`d32824207f5f90a41e1d9e2dbc35ad0a63cf668ef5251d26ff0ba6d466cddacb`，`serial.log`为`2fd5e984bdf46b0abe2487bb23c3f09434af965e2a1fe8db42ec6efd977be951`，`serial-derived.xml`为`898a78eada585b73967b480cfa7602a0797ddfb675d98f883d16bc4b3d671934`，`final-verification.json`为`486931df3a7177d1662c1d87bb9f4a097dddac4149d902c604f7c2bfb282d7c4`，执行记录为`26099240df619b2a796bd8847d55e0f9bdf52393faf8347fbee644a3ea97e2b3`。

## 同文件多个测试类的归属

`Tests/BalloonSpaceTests/ContextMenuTests.swift`声明了两个不同的`XCTestCase`类，并在多个extension中继续定义方法。按类和extension边界复算，`ContextMenuTests`有42个测试方法，`MenuStructureTests`有7个。原运行器只取每个文件遇到的第一个类名，再把文件内所有`test...`方法都记到该类，因此把7个`MenuStructureTests`方法错归到`ContextMenuTests`。方法总数仍是123，但旧身份集合有7项需要从错误类名移除，并以正确类名新增。

以运行HEAD`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`为基线，仅对runner列出的9个新增测试源文件按类和extension核对：基线有60个测试身份，当前有123个，新增64个、移除1个。唯一移除项是`ContextMenuTests.testConnectFansOutToTheWholeSelection`。因此当前统计是123个必需身份，其中64个相对该基线为新增，不能把“64新增”误读成全轮必需方法数。

逐项对照正确的源码类与extension归属后，`ContextMenuTests`42个方法都以`BalloonSpaceTests.ContextMenuTests`身份通过，`MenuStructureTests`7个方法都以`BalloonSpaceTests.MenuStructureTests`身份通过。7个`MenuStructureTests`方法为`testTopLevelRuntimeItems`、`testTopLevelRuntimeItemsFireTheirActions`、`testMenuBarLayerMoveSharesTheSameTwoLevelStructure`、`testMenuBarKeepItemTogglesBackToNormal`、`testDisabledParentDisablesSubmenuItemsNatively`、`testMenuBarMoveOnceGreysOutWhenNothingCanHold`、`testCanMoveOnceIsFalseForAnEmptySelection`。`final-verification.json`保存的123个正确类/方法身份与两个XML的case身份集合完全匹配，必需方法均通过。

D1菜单新增行为用例已在原始串行记录中逐项通过，包括单球连接最上层窗口、无目标时置灰并解释、双球只发一条连接、三球禁用普通连接但保留「永远在一起」、动作使用手势选择快照、窗口关闭后拒绝陈旧连接，以及通过App后端并保存端点比例。D2设置、运行应用列表与节能状态机新增方法位于并行XML，均以源码中的正确类名和方法名逐项出现，且无failure/error/skip。

## 执行器状态边界

测试阶段本身均exit 0。初始执行器最后因未找到`runs/initial/serial.xml`而把整轮状态写成`failed`；之后独立校验器从不可变的`serial.log`生成`serial-derived.xml`，没有重新运行测试。`final-verification.json`明确记录这是只读复核、未重复测试，并保留了初始runner的收尾错误。它根据每个`XCTestCase`类及extension恢复正确身份，确认123个必需方法全部通过。测试后的`packaging/Info.plist`build5到build6变更仅属版本元数据；`packaging-metadata-after-test.json`记载其他289个输入不变。
