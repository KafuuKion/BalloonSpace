# 真实Metal像素测试准备

日期：2026-10-01。状态：准备完成，仅通过Swift语法parse，未构建或运行测试，尚无红绿结论。

新增测试：`Tests/BalloonSpaceTests/DeflatedOpacityTests.swift`。未修改生产代码、既有测试或全局状态文档。文件所有权交回Root，下一步由Root保持原shader进行old-red，然后应用修复后进行new-green。

## 固定输入及实际执行路径

使用仓库`Resources/meshes/`全部7种现有资产的standard关键帧作为固定边界，同一场景只替换逐顶点lambda、用户alpha、材质或花纹。`regionShape=0`阻止额外放气态几何低通影响这项隔离测试。`fillRatio=1`、气嘴和质心是满足快照结构的固定值，不据此声称真实放气态物理快照。没有创建PhysicsWorld，没有Notes或物理步进。默认水晶材质的实际参数由现有materialParameters读取。

执行路径是`BalloonRenderer.register`、生产`prepareGeometry`、生产`render(texture:)`、512×512 BGRA8离屏纹理与实际Metal像素读回。灯光、高光增益为0，消除高光对片元最终alpha的附加影响。保留生产默认平滑、细分与4xMSAA。逐顶点断言核实快照的统一lambda经边界、内部、插入点路径仍一致；源代码确认这些步骤只截断、加权或线性插值lambda，没有根据固定几何重新计算lambda。

采样从prepareGeometry后的真实三角网格选取完整像素，要求像素4个角都在同一个三角形内；按插值后的现有centerness排序，使用最大者作为中心、最小者作为近边缘。中心没有用世界质心或包围框中心替代。孔洞从对应实际孔环多边形选择带一个像素间隔的内部格点，要求实际alpha为0。测试因此覆盖donut、treble的孔与各凹形。

## 最小方法清单

- `testLowStretchCrystalCenterUsesExistingEdgeOpacityForEveryShape`：7形状×none/agate/cloud花纹，lambda=1。中心与近边缘的实际alpha分别符合已有边缘遮盖力和用户alpha合同。旧shader真实Metal中心alpha低于该合同，因此中心断言应红。
- `testLowStretchCenterStillHonorsUserAlpha`：7形状，lambda=1，用户alpha=0.5与1。既有边缘倍率计算经过各顶点钳位、光栅插值后的预期，与实际像素相符；alpha=0.5中心必须低于alpha=1。旧shader第一条中心预期应红，用户alpha仍生效的单调关系可通过。
- `testStretchTransitionIsContinuousAndRestoresStandardCenter`：round同一网格，lambda从1.349到3.001，包括1.35和3两端的±0.001及区间内32点。连续变化上界从现有水晶边缘中心差和smoothstep最大斜率推出，不新增观感阈值；高端保持旧alpha合同；低端必须比高端更不透明。旧shader两端中心alpha相同，最后一条应红。
- `testStandardMaterialsAndPatternsKeepExistingAlphaContract`：round的4材质×3花纹×lambda=3及4.35，用户alpha=0.5；另覆盖7形状agate、lambda=4.35。每个完整覆盖采样都比较现有原alpha合同。预期old-red与new-green均通过。
- `testLowStretchMaterialsWithNoPositiveEdgeGapKeepExistingAlpha`：round的matte/metal×3花纹、lambda=1、alpha=0.5。非正边缘中心差不被新增逻辑降低，预期两版均通过。

低拉伸参考只使用已有边缘倍率，不镜像新smoothstep插值公式。高拉伸与非正差参考是用户要求保留的原合同。所有最终断言均核对实际Metal输出，而非仅验证CPU公式或shader字符串。目标格式是8位alpha，容差为2/255，覆盖量化和光栅浮点舍入。没有设定新的视觉阈值。

这些方法覆盖花纹none/agate/cloud；`BalloonDecor`叠加图案、窗口辉光、选中描边与连接线仍交Root安排既有对应测试，本文件未重复这些完整套件。

## 可选输出与调度

设置`BALLOON_DEFLATED_OPACITY_OUTPUT_DIR`时，每个固定输入输出透明背景实际Metal PNG、通过既有RenderPreview.write从同一Metal纹理合成的统一白底PNG，以及采样统计JSON。JSON包含形状、lambda、材质、花纹、用户alpha、视口、每个实际采样的坐标、centerness、alpha、已有边缘与原标准合同预期。未设置时不写任何项目目录。old-red/new-green须使用不同目录，Root负责记录执行commit和原始测试日志。

约106次512×512离屏绘制，全部串行Metal。预计复用构建后15至90秒，包括可选PNG导出；这是基于帧数与小纹理输出量的估算，未测量实际耗时，不是性能结果。编译由Root统一4路调度，本任务未编译。

已执行的唯一Swift校验：`swiftc -frontend -parse Tests/BalloonSpaceTests/DeflatedOpacityTests.swift`，退出码0。parse不检查模块接口或运行行为，Root仍需真实构建、旧实现红控及修复后绿控。
