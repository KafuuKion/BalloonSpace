# 2.x三态形状参考与压力分离候选

2026-09-23，决策269。状态：data Kernel数学门55/55通过（保留原53项），两项故障注入红控各53/55；round与treble完整270帧周期已归档，均0 stop/cross/invert且放空恢复成立。treble孔normal至max增加70.59%，缩孔未成立；产品形态与手感未验收。1.x、Sources、公开产品接口和资产格式不改。

决策268的均匀面材料候选已在两形状的固定normal参考对照中实现上颈长宽同增：round上颈38.428→50.570mm，treble14.895→19.367mm，所有预定截面也变宽，回程恢复。额外软区不是这项行为的必要条件，后续候选采用均匀面材料，移除膜与气嘴边DistanceConstraint，仅保留knot跨边。数据见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/README.md`。notes在该材料下的固定支撑大外力对照已完成，删边释放表现较留边版差，不能称手感通过；详情见`docs/handoff/v2-membrane-energy-and-pressure-2026-09-23.md`及其数据目录。

## 原理与最小入口

三角材料已经承担拉伸。当前共同X若同时控制无应力参考与面积目标，实际位置等于X时二者都零能，不能由此提供所需压力。因此新候选将normal以上的参考形状比例与充盈面积分开，公式与限定解析例见`v2-membrane-energy-and-pressure-2026-09-23.md`。

X_raw为既有关键帧插值；A_raw为它的外环减孔净面积，A_normal为normal净面积。fill<=0.5沿用既有共同X，以保留放空至normal的松弛近似。fill>0.5取`X_mat=c+sqrt(A_normal/A_raw)*(X_raw-c)`，c为参考点中心。每次输入都做整体归一，保持一个可拼合的参考几何；不逐三角归一，也不只改max端点。

三角材料metric只读X_mat。共享腔A_goal、历史逐三角面积目标仍读X_raw；接触参考仍读normal的restPositions，实际粒子位置不重设。于是材料实际拉伸可以形成正压，期望形状的长宽比例仍可由资产给出。结口跨边保持原样，其最终形态须随动态结果审查，不添加末尾搬点或保护帽。

仅在`stepGlobalMaterialExperiment`新增一个实际A/B入口，默认仍为共同X，新候选由sharedCavity驱动显式选择。旧常规step及localCells的默认口径不因共用更新方法而改变；每次step重算当次参考，不残留前一次模式。旧结果因此仍可按旧调用重放，后续验收结束再收口研究入口，不新增产品设置或通用配置框架。

## 静态参考的已知贡献

同一固定材料截点下，整体归一后的max上颈长为round37.517mm、treble14.768mm，均略短于normal的38.428mm、14.895mm。因此新候选若产生上颈伸长，不能直接归因于参考已经把它拉长。参考root宽仍会增加：round11.531→14.071mm、treble7.994→9.828mm；对最终宽度应如实区分参考形状和材料受压两种贡献，不能声称全部来自压力。来源为独立静态目录`shape-pressure-separation-design/`，不是动态观测。

## 数学门与下一步

保留原53项数学回归，新增独立的面积角色检查，包括normal与非端点fill；核对低fill/normal和旧模式不变。另用真正的coupled-step简单均匀面材料夹具：在x=X_raw且fill>0.5时，旧共同X无内力，新参考因材料实际伸展发生收缩响应并产生正压。单步响应不当作静态平衡。诊断与实现共享实际材料参考入口，旧驱动不得继续用raw X冒算新模式的材料J。

新增测试做两项真实故障注入红控：让新材料参考误读raw X；让A_goal也被归一。日志、故障差异和正确版本留档，不加入运行时故障开关，不因失败放宽标准。Sources未改，本阶段不跑Core参考表或全套Swift测试。

数学门通过后，才在round与treble上运行完整三态周期，保留现有子步与预算，量实际压力、完整上颈、knot/lip、孔、形态和回程。与并行notes结果一起决定是否进入七形状及产品质量/阻力、地面/窗口和多球。原型尚未通过的行为不交给Claude凭旧总结假定已完成；关键模型收口后再集中交接范围清楚的实现与验证。


## Data Kernel数学门结果（269阶段快照，当前状态见本页顶部）

显式`inflationReferenceMode: .normalAreaAboveNormal`候选仅在`stepGlobalMaterialExperiment`与`.sharedCavity`组合时可选，默认仍为`.sharedGeometry`。55/55通过，原53项回归完整保留；让新材料参考误读raw X、让A_goal也误用归一面积的两项故障注入红控各为53/55。切换模式每步重算参考，切回默认无残留。常规`step`、旧`.localCells`及Sources未改。证据与红控差异见`data/investigations/rehaul-2026-09/behavior-prototype/kernel/shape-pressure-separation/README.md`。round与treble真实资产周期已完成并归档：实际压力0→31.376/30.620N/m，上颈长度38.428→49.424mm及14.895→19.189mm，各测量截面宽度增加；但treble实际孔面积增加70.59%，不符合缩孔期待。raw normal已包含round水滴形，不能归因于新模式。全部周期0 stop/cross/invert，放空恢复成立，不代表产品形态或手感通过。周期数据、资产来源核对、runner及图见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shape-pressure-inflation-cycle-2026-09-23/README.md`。


历史阶段待办已由后续决策接续。当前271唯一tau=0.04s notes短段与完整固定支撑384帧已完成，末态仍有速度，产品手感未验收；272已定世界接触及作者几何设计合同，全部尚未实施。当前状态见`PROJECT_STATUS.md`顶部和`docs/handoff/v2-objective-material-dissipation-2026-09-23.md`。


## 270动力学与形状周期阶段更新（历史快照，当前状态见本页顶部）

269周期已经完成，数值和raw资产来源核对见上方目录。270材料质量与隐式空气阻力限定动态已完成，notes完整D轨结果见当前状态入口。实际notes normal质量构造见`data/investigations/rehaul-2026-09/behavior-prototype/physics-1x-mass-drag-audit/README.md`与`notes-normal-asset-values.json`。
