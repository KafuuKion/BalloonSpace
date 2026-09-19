# A4水位渲染

目的：把IF-10的每腔液面画在球皮内，并保持孔洞与喉道不归属任何腔。实现只改`BalloonRenderer`：资产注册时把`chambers[].vertexIDs`在既有材料UV上栅格化为512×512 R8离散腔掩码，片元最近采样该掩码后读取同下标的液面uniform。没有插值整数region，也没有新增快照字段或物理开关。当前7个产品资产中donut有6腔，其余各1腔，故uniform固定为6槽。

红测：改动前`testLiquidSurfaceChangesSubmergedPixelsAtProductionRenderEntry`在round冻结快照中传入region0液面，改变像素数为0，断言`>400`失败。原始记录复制为`production-entry-red.log`。

绿测：同一产品离屏入口在改后通过。先画干帧与IF-10湿帧，再把同一个`BalloonRenderer.liquidSurfaceVisible`设为false并重画同一湿快照，输出逐字节等于干帧，覆盖暂停时旧快照仍在的即时隐藏路径。`production-entry-green.log`：1项，14.882秒。

几何判据：`testLiquidMaskLeavesDonutHoleAndBunnyThroatUnpainted`对满水输入采样。donut内孔alpha<8，bunny`t0`喉道探针的干湿BGRA完全相同，证明它没有取邻腔`c1`液面。`mask-regression-green.log`：1项，14.615秒。

人工观感图：`final/`含7个冻结产品形状各3张：`static`是水平零波，`sway`是倾斜法向加6mm驻波，`flipped`是法向反向。它们是同一生产渲染入口的受控IF-10输入，用于审阅水线是否可读、球皮高光和半透明是否仍在。三个受控静帧不能证明时间连续性，也不是实际半水物理状态的晃荡或翻转验收。`donut-static.png`显示内孔保持空白，`bunny-static.png`显示耳部喉道不被主腔水色跨越。`seven-shapes-green.log`：1项，20.558秒。

图像默认写临时目录。只有设置`BALLOON_LIQUID_SURFACE_OUTPUT_DIR`才会持久写入，避免普通测试覆盖本目录。

## 主代理合并与直接验证

AppDelegate在物理线程调用world.step之前同步既有`PhysicsWorld.liquidSurfacesEnabled`，主线程同时同步Renderer的显示选择；设置持久化记录见相邻`liquid-surface-setting/`。没有Core或公开接口变更。

补充`testEachDonutChamberUsesItsOwnSurface`逐个给六腔传入液面，每腔都必须产生独立的像素变化。故意把着色器腔编号全部固定为0，实际1项15处失败，恢复后通过。`chamber-red.log.gz`保存完整原始输出，`chamber-red.log`仅把失败时重复打印的巨型像素数组省略供阅读。初次绿测`chamber-green.log`为1项1.320s，随后完整合并再次验证。

合并定向命令：`scripts/dev/test_fast.sh --scratch-path /private/tmp/balloon-a4-settings --workers 2 --filter 'LiquidSurfaceRenderTests|SettingsTests.testLiquidSurfaceVisibility|EDRHighlightTests|LightingTests.testRenderedGlowHasNoHardEdge|LiquidOutflowTests.testLiquidSurfaceSnapshot'`。共12项、退出码0，脚本墙钟40s含增量编译；日志见`integration-green.log`及本目录`test-fast-*.log`。它覆盖设置、快照、七形状受控输入以及共用着色器的EDR与窗口光斑，不代表全部套件或真实水球物理验收。

逐行栅格化核查：`python3 data/investigations/liquid-surface-rendering/compare_region_masks.py`抽取当前生产填充循环，与原奇偶射线计算比较七资产的512×512掩码。184万像素差异0，单轮纯计算合计75.10ms到1.11ms，原始值见`mask-raster-comparison.json`。机器MacBook Air M5、16GB、macOS26.5.1、Swift6.3.3、swiftc -O。数字不含Metal纹理上传，也不是启动或每帧性能。

本轮只完成显示链路。真实半水球在拖动、旋转、挤压下的水位与形变一致性，仍需与A2排水和C8水球形态一并验证；正向目标以BEHAVIOR-ACCEPTANCE.md为准。未启动第二个主应用，未重建正式bundle。
