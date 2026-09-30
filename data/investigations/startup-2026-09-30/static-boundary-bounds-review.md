# 静态边界过滤数值证书

当前实现只过滤原静态边界循环中可证明不接触的框。原Geometry.segmentsIntersect、BoundaryCCD.segmentsIntersectAtRest及其coordinate、orientation和projection容差均未修改。World.ringSetsIntersect只提前返回边界不相交，bodyPairIntersects中的共享喷嘴knot检查仍在其后执行。Kernel中的孔包含判断仍按原顺序执行。

## 输入范围与回退

以参与本次循环的全部边建立联合框。L取联合框对角线长度与全部边长度的最大值，使用与旧pairLengthScale相同的减法、平方、求和和平方根表达式。IEEE单调性使联合框对角线不小于任意两端点距离；直接边长又被显式纳入最大值。因此L不小于旧静态pairLengthScale。旧静态的位移为零，其结束长度和距离与起始值相同。

只有全部端点有限、绝对坐标不大于2^100、L介于2^-100与2^100、最短边l_min不小于L·2^-20时启用过滤。其余输入完整执行旧循环。空环、零长边、极短边、非有限坐标及极端平移均不筛除。由于每个pair的长度尺度至少为l_min，全部相关平方、容差和长度平方远离上溢与下溢。组件为零或次正规数时的绝对舍入误差仍远小于以下保守上界。

## IEEE误差界

使用u=Double.ulpOfOne=2^-52，取一整个相对ulp而非半ulp作为上界。每个坐标差的绝对误差不超过2uL；双项点积或叉积的乘法和求和误差不超过8uL²。把坐标差误差一并纳入，旧orientation表达式相对于精确输入点几何叉积的误差小于32uL_pair²。旧orientationTolerance按原表达式为512uL_pair²，其两次乘法的舍入不可能将其降到32uL_pair²。因此旧oppositeSigns两侧超过容差时，其符号也是精确几何符号。轴对齐框分离时，真实线段不能产生这种严格交叉。

点落在线段的旧判定另外允许横向容差。记E为旧函数已舍入的边向量，R为已舍入的点相对向量，l为旧length。将旧projection判据反解到精确E·R，其区间为[-CT·l-8uL², rounded(|E|²)+CT·l+8uL²]；精确E×R的绝对值不超过OT+8uL²。这里CT和OT取联合L对应的旧容差上界，乘积和区间端点的舍入亦被8uL²上界覆盖。

沿E分解R。平行分量的端点外伸由CT·l和projection误差除以|E|确定，垂直分量由OT和cross误差除以|E|确定。|E|²的舍入误差小于8uL²，且长度平方和平方根的相对误差小于4u。l_min≥L·2^-20确保分母与这些误差充分分离。8uL²≤OT/64，16uL²≤OT/32，坐标相减及计算边端点的误差又小于CT/64。合并这些项，任意旧函数接受的点在任一坐标方向上，距原始边框的外伸严格小于3·(CT+OT/l_min)。旧length≤coordinateTolerance的退化分支在证书范围内不可能成立，因为l_min/L≥2^-20，而CT/L=256u。

实现取M=8·(CT+OT/l_min)，在除法、加法和最终乘法后使用nextUp，再对框最大值加M后的结果使用nextUp。因8大于已经推导的3，M严格覆盖上述界；它不是经验误差倍数。只有两个框沿至少一轴相距大于M才跳过。相交或不确定时仍调用原窄相函数。每个被保留边对的调用顺序、过滤回调参数与返回值均不变。

## 必须保留的反例

a=(0,0)、b=(1e-12,0)、c=(0,1e-4)、d=(0,1)。旧pair尺度约为1，orientationTolerance约1.14e-13，c对ab的cross=1e-16且projection=0，故旧函数判接触。仅按coordinateTolerance约5.68e-14扩框会错误筛除。当前证书因极短边回退，保留旧true结果。

## 验证状态

新增StaticBoundaryBoundsTests覆盖正常网格确实筛除、接触不筛除、短边反例、极端/非有限回退、1200组随机边界及edgePairAllowed、不同尺度和横向容差附近点、600组Kernel单环拓扑与旧自相交循环对照、带孔的边编号及过滤对照。轨迹版Release组合日志中的静态边界6项差分测试均通过；`release-static-bounds-tests.log`组合共141项、1项profiling跳过、0失败。该验证比较原返回结果，没有修改旧函数作为参考。[组合测试](release-static-bounds-tests.log)。

该静态框过滤对应的边界框范围和误差证书如上。样本调用占比仅表示潜在工作量，不代表已实现的加速幅度。主线程另有static-bounds 600 profile正在运行，本记录不预填该运行结果。


## 独立编译入口

P3StaticBoundaryBounds纯辅助函数现位于Kernel.swift的Geometry与BoundaryCCD附近，避免Kernel静态环检查依赖P3ContactMath.swift，保留Kernel.swift与KernelTests.swift独立编译入口。实现及误差证书不变。World继续访问同一辅助函数。原P3ContactMath.swift新增块已移出，文件保留。此次移动未执行构建或同步prototype。
