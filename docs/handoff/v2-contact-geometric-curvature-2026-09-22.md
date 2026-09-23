# 2.x接触几何曲率候选

日期：2026-09-22。接触距离精度已修正，notes在同协议第42帧保持阶段仍以`stalled`停止。本文批准一次冻结状态的离线候选，不代表动态行为通过，也不修改1.x。

## 目标与边界

先前诊断同时发现了法向精度缺陷和二阶几何曲率遗漏。法向修正有独立数学红绿，但真实轨迹仍不通过。下一步保持精确接触能量、梯度、材料、共享压力、dHat、抓取柔度、CCD和outer预算，仅改善二阶近似。与上一阶段不同，本阶段明确允许改变接触Hessian近似，不得把它描述为只换矩阵表示。

对活动接触，现有近似仅含`w*J*Jᵀ`，其中`J=grad(d)`、`f=E'(d)<0`、`w=E''(d)>0`。真实接触Hessian还含`f*Hessian(d)`。该项不一定正定，因此不能直接全部加入当前正定求解。本候选保留其正曲率部分，避免把实际很陡的方向误当作平坦方向，同时继续使用同一精确能量做line search。

## 内投影的两个几何方向

令`e=b-a`、`L=|e|`，T为有向单位切向，N为从边指向顶点的单位法向，s为当前边内投影参数，d为正距离。对任意位置方向delta，定义两条线性行：

```text
A = T · (delta_v - (1-s)*delta_a - s*delta_b)
B = N · (delta_b - delta_a)
d' = N · (delta_v - (1-s)*delta_a - s*delta_b)
d'' = -2*A*B/L - d*B²/L²
```

前一行A表示顶点相对投影点的切向运动，后一行B表示边的法向转动分量。这条二阶导数可直接从`d=abs(cross(e,r))/|e|`推导，并应与已保存真实方向的c0、c1、c2公式核对。

把A和B写成自由DOF上的行向量aRow、bRow。现原型按整颗粒子固定两个坐标，每个自由粒子内的T和N正交，因此两行也正交。应先移除固定粒子的DOF，再计算行范数，不能先对包含固定DOF的矩阵取正部分。若两个边端点都固定，则bRow为零，距离对唯一移动顶点局部线性，不加几何曲率行。

在非零行对应的正交单位基上，`f*Hessian(d)`只有以下2x2非零部分：

```text
u = (-f/L) * |aRow| * |bRow|
v = (-f*d/L²) * |bRow|²
M = [[0, u], [u, v]]
lambdaPlus = (v + hypot(v, 2*u)) / 2
positiveEigenvector = (u, lambdaPlus) / hypot(u, lambdaPlus)
```

边内活动接触的u正，M恰有一个正特征值和一个负特征值。用上述正特征向量组合单位aRow、bRow得到qRow，增加一条二阶行`lambdaPlus*qRow*qRowᵀ`。无需通用特征分解、阈值、倍率或对角正则。

新近似为`H_new=w*J*Jᵀ+(f*Hessian(d))_+`。它与真实接触Hessian之差是负曲率部分取相反数后的半正定矩阵，所以局部二次模型保留了被旧近似遗漏的正曲率。此性质不能代替真实line search和场景验证。端点点点距离的Hessian半正定，乘f后不再有正曲率，沿用原行即可。

## 复用分离求解

保留原接触行的精确一阶系数f、二阶系数w和Jacobian J。新增几何行的一阶系数为0、二阶系数为lambdaPlus、Jacobian为qRow，进入现有接触与共享面积小系统。不得给它增加能量项或额外力，也不得把大系数直接塞回K0。固定节点、能量与梯度因此保持当前定义。

## 冻结实验与后续门

输入取`notes-contact-distance-precision/full-failure-replay.json`的真实第42帧入口及已保存的子步状态。先核对上述方向二阶公式、正曲率行及固定边退化情况，并用故意漏行的错误实现证明新判据会红。无需扩大为通用矩阵审计。

在相同冻结输入上比较当前近似和候选的未缩步方向、真实gradient内积、材料可行性、CCD尺度、line search尺度、实际能量下降和停止原因。记录实际结果，不能为了通过修改预算或设置一个事后门限。旧失败若没有逐位重现，应如实记载，不多轮追逐舍入分支。

若候选在该实际输入上改善接受步与推进，提交离线证据后再接入正式原型并跑既有数学回归、notes前缀与完整手势。若新小系统数值失败或没有改善，保存反例，不加下一层补偿。只有完整跟随、可见局部形变及松手恢复改善，才能进入原有round与treble回归；零交叉或有限数值本身不代表通过。


## 当前状态（2026-09-23）

冻结证据已从提交`dfd2acd`保存至`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-geometric-curvature-freeze/`。公式红绿3/3、故意漏行0/3；frame42 base stalled、candidate completed且16个outer全部接受，line search零折半，但单帧最大位移84.2996mm。因此只称冻结推进，不称动态成功；该冻结试验本身不包含正式数据原型接入或完整动态结果。1.x仍为1.2.2build16，未改动。


## 决策263进度（2026-09-23）

接触几何正曲率行已接入独立`behavior-prototype/Kernel.swift`数据原型，来源提交`847fcfe`，本次按显式路径归档两份源码快照及`kernel/contact-geometric-curvature/`。数学门50/50通过；故意漏掉正式组装行时为49/50，唯一失败是独立小系统矩阵回归，说明实际Schur组装需要该低秩行。能量、gradient、参数、CCD和每子步8次outer预算均未改动。既有测试日志已留档，本次未重跑测试。notes动态已完成：12帧前门和一次从初态开始的384帧完整手势均结束，0严格交叉、0材料反向，minGap5.600561e-6m、minJ0.376319。frame24实移199.621mm/目标200mm，峰值抓力18.943N；hold末形变62.428mm，release末0.360mm，下降99.423%。release首3帧最大位移106.630/135.807/103.343mm，故仅称拓扑与最终恢复成立，不称手感通过。主代理目检关键帧轮廓，拉动和保持连续折弯，末态接近初态。随后的一次有界释放能量诊断显示f264总能量0.412550936J，移除grab势能0.000531268J后，release入口能量为0.412019667J。状态连续，出口速度由位置差回算的误差为0；40个release子步的出口最高能量0.260607532J，没有超过入口。f265s1（该帧第2个substep）局部最大回升0.004852057J，不能省略，但不足以将整段强回弹定性为数值注能。主量级支持释放前储存的弹性能驱动回弹。原型乳胶总质量仅2.8g，未接产品内容物、附加质量和气动阻力，产品观感仍未验收。

既定后置4条回归已完成：round与treble径向各165帧、round与treble充气首3帧，均0严格交叉、0材料反向，并保留相应形变与松手衰减。曲率实验按既定阶段收口，数学门与原型动态回归完成；这不表示产品手感通过。决策265的内部面积份额与共线边拆分问题仍未修复，具体接触模型待选择。默认单SVG通常自动生成合理三态，手动编辑是独立能力，不要求每次手改。

动态证据见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-geometric-curvature/`，有界能量重放与脚本见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-release-energy-diagnostic-2026-09-23/`及上级driver。

决策265的接触离散反例仍未修复；决策266边界积分候选的独立Kernel数学门正在进行，尚未跑动态，见`docs/handoff/v2-contact-discretization-review-2026-09-23.md`。


## 补充来源核对（2026-09-23）

更正后的notes刚度来源只读审查见`data/investigations/rehaul-2026-09/behavior-prototype/notes-stiffness-provenance/README.md`。真实构造链为`makeSharedInflationReference`→`makeLocalInflationReference`→`makeLocalShapeReference`→`makeNormalSlackReferenceShape`；最后一步把全部distanceConstraints（包括knot）的restLength改成normal态两端距离，compliance按最终restLength/EA计算。因此原始未拉伸边长和deflated结长是覆盖前输入，并不直接决定当前刚度。统一EA为20N（主体）、颈6N、结100N，μ约73.95；未继承旧notes抓取防穿衰减或notes专用加硬。标准态几何和三角划分确实继承，但这不构成release动态因果结论。

决策263实验按现有数学、notes完整手势、释放诊断和后置四回归门收口；产品手感仍未验收。同一既有阶段的round/treble 270帧完整共享腔充放气周期已完成：两者均0 stop、0严格交叉、0材料反向，放空恢复成立。主代理已看固定比例主图与颈图，standard与参考重合、放空恢复、max主体可辨识；没有把max参考差异判作失败。treble实孔面积normal至max增加3.234889%；max帧实际孔为max资产参考的59.815%只表示参考差异，不是实际随充气缩孔，也不是硬性失败。视觉材料见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shared-cavity-inflation-cycle-2026-09-23/visual-review/README.md`。`neckAxialLength`仅量nozzle throat端点[93,2]中点至lip[95,0]中点，不含root上方较长渐缩段；4至7mm不代表整个可见细颈，指标语义待下一颈模型明确，未改测量或资产。颈部随真实压力鼓起仍未证实。决策265离散反例尚未修复；决策266边界积分候选的独立Kernel数学门进行中，未跑动态。默认单SVG自动生成合理三态、手动编辑作为独立能力的定案保持不变。


## 颈部材料区与测量待办（2026-09-23）

只读材料审查及图、逐边索引见`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shared-cavity-inflation-cycle-2026-09-23/neck-semantics-audit/README.md`。round与treble中EA6只覆盖nozzle末端六点的5条边，EA100只覆盖knot跨边；root上方长渐缩段按EA20。材料边界图没有给长渐缩段另定起点；round550个、treble620个材料三角仍统一采用同一μ，没有颈区三角标签。root[93,2]至lip[95,0]中点读数不等于整段可见颈长。该发现不是notes专用加硬来源，也不能说明哪项导致当前动态表现。

进入压力驱动颈部建模前，必须先明确可见颈段与末端喇叭口、nozzle及结口的材料区边界，并明确测量端点；不能只调现有`neckEA`参数，或把当前root-lip读数当作完整颈长。本次不改资产、指标定义或参数。1.x维持1.2.2build16；决策266当前只推进接触Kernel数学门，未跑动态。
