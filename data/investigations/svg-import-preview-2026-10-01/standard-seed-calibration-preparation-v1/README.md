# 标准种子静态材料标定与导出候选

日期：2026-10-02。开始时基线5cd6526f3c6ebf2a5c3d6c4e4a028e88f60c6192；Builder已由Root原样集成提交67840e1。本目录只新增独立候选、测试、来源清单及静态审查，不写已有Source/Test/Git/文档。最高状态仍standardMeshPrepared。实际Swift编译、12项测试及SSF生成由Root完成，本目录不宣称已执行。

## 候选入口

candidate/CustomShapeStandardMeshSeedExporter.swift消费CustomShapeStandardMeshBuilder.Prepared。bindingSHA256(prepared:initializationContext:limits:)先做资源检查，再对plan/interior/材料/来源/参考recipe/坐标换算recipe及可变初始化默认值作排序JSON编码，返回SHA。export(prepared:expectedSourceSHA256:expectedPreparedSHA256:sourceID:law:initializationContext:accuracy:meshLimits:limits:)重核源SVGbytes真实SHA、绑定指纹、固定材料、完整边界/ID/角色/区域/内网格，再唯一调用KeyframeGenerator.makeBalloon做局部静态初始化，导出明确standardmeshseed/1.0的Data及SHA。sourceID是caller显式来源label，不解析为路径、不读文件、不作cache key。

种子不是BalloonMeshAsset，不能被App当成.balloonmesh加载。没有keyframes、D/M、areaTables或Delta；不填零、不复制模板、不冒充历史缺失normal。最高stage为standardMeshPrepared。后续Root的独立纯SSF入口可从standard生成真实D/M/Delta/面积表，并以完整compiledRestEdgeLength保留真实气嘴5边及计算诊断ratio。不会通过旧完整资产wrapper的65值前置检查来伪造数据。

## 准确JSON字段结构

以下只展示结构与类型，尖括号内容是说明占位符，不是可执行输入或真实生成结果。只有export返回的完整bytes才是实际种子。

```json
{"schema":"standardmeshseed/1.0","stage":"standardMeshPrepared","vertexCount":"<Int(actual boundary count)>","standard":"<Vector2[] actual standard coordinates>","loops":"<LoopInfo[] outerCCW then holesCW>","nozzle":"<NozzleIndices Codable actual marks>","chambers":"<PlannedChamber[] original planned metadata>","throats":"<PlannedThroat[] original planned metadata>","interior":"<InteriorMesh Codable actual triangles/MVC/UV/distance>","compiledRestEdgeLength":"<Double[] actual full boundary rest>","regionOrder":"<String[] chambers then throats actual names>","material":{"law":{"c1":"<Double>","c2":"<Double>","t0":"<Double>","lambdaMax":"<Double>","hardenExponent":"<Double>"},"lambdaMax":"<Double actual calibrated law>","chamberLambdaStd":"<Double actual common planned chamber lambda>","historicalLSTD":4.354285714285713,"historicalLMAX":5.805714285714285,"initializationContext":{"ringSectorMaxLambdaFraction":"<Double captured mutable default>","knotWidthRatio":"<Double captured mutable default>","knotTipRatio":"<Double captured mutable default>"},"calibratedRegions":"<RegionCalibration[] actual local initialization values>","nozzle":"<NozzleCalibration actual descriptor>","boundaryEdgeOwner":"<Int[] actual full SoftBalloon.edgeOwner>","retainedNozzleEdges":"<[{startID:Int,endID:Int,compiledMeters:Double}] exactly5 actual edges>","nozzleTransitionApplied":false},"source":{"sourceID":"<literal label>","shapeID":"<custom UUID namespace>","sourceSHA256":"<verified SVGbytes SHA>","preparedSHA256":"<verified preparation fingerprint>","referenceSHA256":"<actual frozen standard SHA>","referenceRecipeID":"<actual frozen recipe>","boundaryRevision":"<actual boundary revision>","builderRevision":"<actual builder revision>","exporterRevision":"<this exporter revision>","sizePolicyRevision":"<actual conversion policy>","metersPerSVGUnit":"<actual Double>","neckLengthMultiplier":"<actual Double>","transitionHeightMeters":"<actual Double>","transitionSegments":"<actual Int>"}}
```

nozzle/chambers/throats/interior/loops/standard直接使用BalloonCore原Codable类型，不重新改字段结构。chambers/throats保持历史MeshPipeline保存的原planned metadata；material.calibratedRegions另存实际初始化后的lambdaStd、thicknessScale、maxLambdaFraction、lambdaCap、branchLambda、逐边厚度、膜边/cluster归属、标准/放气参考面积、体积系数和周长。lambdaCap为无穷时用null表达无上限，绝不把非有限数编码进JSON。material.nozzle保存实际descriptor的region/chamber、root/knot/lip、transition、结/唇比和参考root宽。完整compiledRestEdgeLength不是只有5项；retainedNozzleEdges单独指明恰好5条，包含真实唇间闭合边及其nozzle边归属。

## 静态初始化与副作用核对

唯一入口为Sources/BalloonMeshKit/KeyframeGenerator.swift:44-50：makeRegions→SoftBalloon初始化→GasNetwork初始化，不调用generate/generateMax/substep/update。makeRegions委托Sources/BalloonCore/MeshAsset.swift:253-351，创建局部Region并读取显式字段；真实SoftBalloon初始化为Sources/BalloonCore/SoftBalloon.swift:217-336，局部生成环、膜边归属、初始rest及质量。GasNetwork初始化为Sources/BalloonCore/GasNetwork.swift:269-387，只更新传入局部balloon/regions、初始化局部气体数组/links并syncRegions，未做时间积分、IO或全局写入。refreshRegionGeometry:Sources/BalloonCore/SoftBalloon.swift:471-476仅局部面积/周长更新；syncRegions:Sources/BalloonCore/GasNetwork.swift:392-401仅局部气体字段同步。没有调用applyNozzleTransition，material.nozzleTransitionApplied固定false；不得把另一个过渡rest规则混进本合同。

实际材料标定：GasNetwork.swift:274-286可重算未显式团块腔lambda；:288-321可调整管状/普通喉道厚度；:323-331按连接腔压差、气嘴膜长/厚度反求真实气嘴lambda，并调用SoftBalloon.swift:407-414重算rest。Region.swift:140-151为48步二分反求；:427-432是膜压差公式。本候选不改计算函数，输出逐字段与这些真实对象对照，不把固定nozzleLambdaStd=1.15当最终标定值。计划中的lambdaStdExplicit/厚度/极限lambda与nozzle参数必须完整显式；固定SSF材料仅接受完整LatexLaw.calibrated五项位级相等、LSTD/LMAX匹配及所有planned chamber lambda共同位级相同。

MeshInstantiation仍读取可变静态值ringSectorMaxLambdaFraction、knotWidthRatio、knotTipRatio：Sources/BalloonCore/MeshAsset.swift:270-272,324-327,362,371,382。InitializationContext由caller显式给定，导出前后逐Double位比较实际全局值并记录，不设置它们。nozzle厚度/tip/maxStretch/transition及chamber maxLambda均显式，避免其他可选默认分支。不可变编译期常量与初始化默认（例如latexMass、空气环境、初始air/fill、conductance）来源受source-manifest SHA约束，没有引入新可变默认。KeyframeGenerator.traceHandler与SoftBalloon.diagnosticStageHook均未被这条初始化链调用或修改。并发别处若在两次核对间改变再恢复全局值，不能仅靠前后检查捕捉；caller须串行安排初始化及这些设置的变更，本候选不加锁或改全局。

## 拒绝与资源限流

caller显式提供sourceBytes/bindingBytes/seedBytes/textBytes/planEntries/regionPairWork，均须为正整数；源bytes、全部数组项/路径/权重条目及文本先限流再哈希/复制/初始化。regionPairWork覆盖GasNetwork腔间链接构造的区域平方扫描。沿用Builder显式meshLimits与accuracy重验证区域、内网格及两两几何预算。输出和绑定实际字节数再核对上限，不把超限输出返回。JSONEncoder需要在最终大小核对前分配临时编码Data，峰值由结构/文本条目先验上限约束，不宣称流式硬字节预算。

出口拒绝源SHA漂移、Prepared指纹漂移、参考recipe漂移、环结构/方向/原点映射漂移、nozzle角色不符、无完整区域或内部网格、非固定材料、初始化全局配置漂移和非有限/非正标定结果。完成后检查standard/previousPositions不动、速度全零、完整rest全正有限、所有边有实际owner、nozzle5保留边与真实六点路径及owner完全一致。

## 准备测试与本地后续

candidate/CustomShapeStandardMeshSeedExporterTests.swift含12项测试。真实makeBalloon与候选标定region所有导出字段、descriptor全部字段和完整rest逐Double位比较；包含孔与真实两区域几何分割，源/绑定漂移、law/chamber材料不匹配、可变全局默认漂移（不修改全局）、source/binding/output超限、原输入不变及0.6/1.5管长倍率。多区域与单腔孔例是工程测试fixture，不是任意SVG自动拓扑识别。Root仍需实际编译运行；本目录只做来源及禁止调用的静态检查。

种子导出及纯SSF种子入口、保点自动分区均属于本地可独立推进事项。未发现本项依赖外部性能或Notes合并。后续认证/动态App注册/存档属于另一阶段，不能用standardMeshPrepared或这份种子替代验收。
