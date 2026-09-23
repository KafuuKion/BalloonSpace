# normal→max形状参考与面积目标分离的静态核对

来源固定为主仓库`33a19bbea935f15a2c1d301937f63feac120110a`。设计口径见`docs/handoff/v2-membrane-energy-and-pressure-2026-09-23.md`。本目录仅计算现有资产参考几何并审查调用链，未改Kernel、未运行物理。数值由`python3 data/investigations/rehaul-2026-09/behavior-prototype/shape-pressure-separation-design/measure.py`生成，原始结果为`measurements.json`。

## 固定材料截点的静态尺寸

资产来自`Resources/meshes/round.balloonmesh`与`Resources/meshes/treble.balloonmesh`的`keyframes.standard`和`keyframes.max`。量法沿用决策267的`candidate-pressure-neck-2026-09-23/domain-{round,treble}.json`固定边及插值权重，并与其`PressureNeckMain.swift:225-251`一致：每个截点在同一材料边上插值；上颈长度为root、q25、q50、q75、shoulder截面中点折线长度，宽度为同截面左右点距离。没有重新选索引，也没有依据max形态重定肩点。面积依`Kernel.swift:653-658`按外环绝对面积减孔环绝对面积。将整个max参考（边界与内部点）绕normal的root中点`c`统一缩放，比例`k=sqrt(A_normal/A_max)`；平移中心不影响所列长度与宽度。下表长度与宽度均为mm，面积为m²。

|形状|参考|净面积|上颈L|root宽|knot宽|lip宽|
|---|---|---:|---:|---:|---:|---:|
|round|normal|0.073536160|38.428136|11.530938|18.188082|11.327277|
|round|原max|0.129514463|49.789726|18.674154|23.266569|11.900655|
|round|max归一至normal面积，k=0.753514021|0.073536160|37.517257|14.071237|17.531686|8.967310|
|treble|normal|0.073163646|14.894734|7.994016|13.823632|12.267970|
|treble|原max|0.126337642|19.406746|12.914065|20.746985|12.884091|
|treble|max归一至normal面积，k=0.760994096|0.073163646|14.768419|9.827527|15.788333|9.804717|

归一max相对normal，上颈长度round为-0.910879mm，treble为-0.126315mm；两者的参考上颈均未增加，root宽却增加。这一静态事实意味着以后若观察到上颈伸长，需要从材料受力后的实际位置判断，不能把原max长颈的49.790mm或19.407mm直接视为归一材料参考所提供的伸长。结口和末端宽也随整体归一而变化；若将来需要独立结口参考，须另作模型决策。此处不推断动态会怎样。

## Kernel最小依赖路径

`Kernel.swift:307-322`的`InflationReferenceGeometry.positions(at:)`当前产生共同`X(fill)`；`Kernel.swift:1562-1569`在初始化时以fill=0.5生成初始`activeShapeMetrics`与`activeAreaGoals`，normal点必须保持原样。`Kernel.swift:2686-2694`的`updateActiveInflationReference()`是每个子步刷新两者的共用入口；它从同一`positions`既算三角形状metric又算逐三角面积goal。概念上的最小拆分为：每次先取`X_raw=X(fill)`；fill<=0.5时令`X_mat=X_raw`；fill>0.5时令`X_mat=c+sqrt(A_normal/A(X_raw))*(X_raw-c)`，其中A为全部环的净面积；只用`X_mat`重算`activeShapeMetrics`，只用`X_raw`重算`activeAreaGoals`。`Kernel.swift:1576-1579`的全局`areaGoal`须继续读取原`X_raw`，因此max目标仍是上表原max面积，不可误用归一后的normal面积。fill=0.5的两条分支在同一normal点相接，初始化值不变；正比例整体缩放不改变三角方向，但新路径仍需后续实现时检查全fill几何有效性。

`Kernel.swift:2046-2081`的三角材料消耗`activeShapeMetrics`；`Kernel.swift:2087-2103`的历史`.localCells`模式消耗`activeAreaGoals`；`Kernel.swift:2105-2124`的`.sharedCavity`消耗全局`areaGoal`。同一个更新方法也由常规`step`和实验`stepGlobalMaterialExperiment`调用（`Kernel.swift:1623,1632,1755,1783`），因此不能把新归一无条件放进该共用方法：那会静默改变旧`.localCells`运行的三角metric，即使它的面积goal保持原值。最小接入范围应限于明确选用此候选的`.sharedCavity`实验步骤；旧常规步骤及`.localCells`沿用共同`X`。本目录不设计通用开关或实现该选择。接触正常参考仍是`reference.restPositions`，可见`Kernel.swift:2177-2184`附近的接触求值调用，面积归一不应改变该参考。

直接假设Dm和面积goal都来自共同`X`的旧驱动有：`candidate-shared-inflation-reference/SharedFirstStepMain.swift:80-84`自行用同一`activeReference`算metric参考与逐三角goal，但仅验证fill=0.5/60，数值上不受这次normal以上变更影响；`candidate-coupled-material-step/CoupledMaterialProbeMain.swift:103-112`也用`currentX`算面积与行列式参考，只跑前3个低于normal的fill，亦不受数值影响；`candidate-coupled-material-step/CoupledExpandedMain.swift:154-159,240-251`的周期场景经过fill>0.5，`curveGoal`用`currentX`求原面积仍正确，但`minimumDeterminant`用同一`currentX`重算metric，若复用于新候选会报错口径，应改用实际`X_mat`。这些旧驱动按既有模式运行时不修改。
