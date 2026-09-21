# 真实三角局部形态候选短证据

日期：2026-09-21。4条预检与原12场景前置commit为`ef545506397be1747f0b8bae9b4d8798dd4ea3d3`，命令为`bash data/investigations/rehaul-2026-09/behavior-prototype/run-candidate-local-shape.sh`，墙钟约14.6s。固定对侧拖拽前置commit为`7cd133413ad8c10a015cf89304d642e3b825b942`，命令为`bash data/investigations/rehaul-2026-09/behavior-prototype/run-local-shape-anchored-drag.sh`，墙钟约8.45s。

## 候选定义与真实资产适配

本候选保留normal无应力参考、边界membrane与neck只抗拉、knot双向、相同面积曲线、EA、0.0028kg乳胶总质量、面积柔度、阻尼、`dt=1/120s`、2子步和8轮迭代。原angle constraints全部移除，没有与新约束叠加。

局部形态直接读取资产`interior.triangles`。round使用96个边界节点和228个内点，共324个独立物理粒子、550个真实三角；treble使用144个边界节点和238个内点，共382个粒子、620个三角。normal内点取资产标准坐标对应的MVC重建结果，deflated与max内点只在初始化时由`meanValueWeights`重建；运行时内点独立积分和求解，没有逐帧MVC硬插值。两形状三态输入均为0个反向或退化单元，三角面积和等于外环减孔的真实材料面积。

总质量仍为0.0028kg，但粒子数和质量分布改变：按normal三角面积把每个单元质量的1/3集总到三个节点，再核对总质量。该候选不能称为相对上一候选的单因子实验。

每个三角使用normal参考`Dm`与`F=Ds*Dm^-1`，`C1=(|f1|²-|f2|²)/2`、`C2=f1·f2`。`mu2D=membraneEA/sqrt(normalNetArea)`，round为73.753N/m，treble为73.940N/m；每行compliance为`1/(mu2D*A0)`。两个约束允许统一缩放为零能，形态强度从fill0到normal按smoothstep增加，normal以后保持不变。这给局部截面连续剪切支撑，没有钉孔半径。

round由96条角约束变为550个三角、1100个标量形态行；treble由144条角约束变为620个三角、1240个标量形态行。边界距离行仍分别为97和145，面积行均为1。预检360个实际完成子步的成本中位275.0us、p99为481.5us、最大487.0us，使用Apple M5、arm64、macOS26.5.1上的`swiftc -warnings-as-errors -O`构建，原始环境输出见`environment.txt`。本批结束后补录环境，运行期间未采样负载，因此不声称空载或正式产品benchmark。上一候选相同4条场景的332个子步为105.0us、153.0us、155.0us。约束行数、粒子数和实际运算量均不同，不能把耗时差当成同工作量回归。

## 检查

内核17项全部通过。故意改错`C1`第3点梯度后，有限差分检查真实由17/17变为16/17。适配与指标11项全部通过，新增检查确认两形状三角面积覆盖真实材料域，且三角质量集总后总质量误差为0。SVG通过`xmllint --noout`，JSON均可解析。

## normal与短增压预检

4条场景均执行到末帧，0边界真交叉、0三角反向。「执行到末帧」只描述控制流，不表示产品行为或观感通过。normal静置是定义性检查。

|shape|场景|整体/边界去刚体形变峰值|孔面积首末|neck轴长首末|root宽首末|lip宽首末|最小单元面积比|
|---|---|---|---|---|---|---|---:|
|round|normal无外力60步|4.96e-12/1.08e-11mm|0/0m²|4.245/4.245mm|11.531/11.531mm|11.327/11.327mm|1.000|
|treble|normal无外力60步|1.42e-11/1.96e-11mm|0.000705935/0.000705935m²|7.207/7.207mm|7.994/7.994mm|12.268/12.268mm|1.000|
|round|normal到fill0.6，30步|8.175/11.527mm|0/0m²|4.245/4.459mm|11.531/11.736mm|11.327/11.501mm|0.810|
|treble|normal到fill0.6，30步|11.951/14.996mm|0.000705935/0.000733907m²|7.207/8.012mm|7.994/8.419mm|12.268/12.715mm|0.843|

treble孔面积在短增压中增加3.96%，没有重现上一候选缩至6.17%后自交的反例。两形状neck轴长、root宽和lip宽均同时增加。round与treble末态面积残差分别为7.29e-8m²与-2.64e-7m²，有效2D压力分别为-0.00146N/m与0.00529N/m。增压后的边界形变是相对normal的变化量，本身不是失败；是否符合连续预期形态仍需结合SVG和用户图像判断。

## 原12场景

预检通过后，脚本按约定运行原12场景。4条执行到末帧，8条明确失败。

|shape|场景|首个失败帧|边界新增真交叉|反向三角|失败状态|
|---|---|---:|---:|---:|---|
|round|inflation-cycle|1|2|1|`invalidTopology`|
|round|ground-drag-release|8|1|2|`invalidTopology`|
|round|deflated-ground-idle|3|0|1|`invalidTopology`|
|treble|static-deflated|14|0|1|`invalidTopology`|
|treble|static-max|1|4|1|`invalidTopology`|
|treble|inflation-cycle|1|21|20|`invalidTopology`|
|treble|ground-drag-release|5|1|1|`invalidTopology`|
|treble|deflated-ground-idle|3|0|1|`invalidTopology`|

执行到末帧的是round三态静置与treble normal静置，其中round static-max边界去刚体形变峰值为10.997mm，仍只记录测量。失败帧CSV、SVG和摘要保留面积、孔、压力、neck、边界交叉、反向单元与最小面积比。

本轮只证实这些启动或地面轨迹失效，未隔离原因。低fill形态刚度较低、内点是独立有质量粒子、面积力只施加在边界以及固定积分预算都可能影响内部响应；当前证据不能把无接触的deflated启动首步反向直接归因于CCD或自接触。该问题作为下一入口，本轮不再加候选或调参数。

## 固定对侧20mm拖拽与松手

两形状均从normal开始，gravity为0且无ground。抓点沿既有几何规则取远离neck的真实主体边界节点；anchor从真实外环的非nozzle节点中取距抓点最远者，`inverseMass=0`。拖拽方向取anchor到grab连线的法向，30帧缓慢移动20mm、15帧维持，再解除grab并保留anchor观察120帧，即1s。

单点anchor仍允许整体绕该点转动，所以形变指标先用边界真实节点做质量加权刚体对齐，去除一个平移和一个旋转。两形状去刚体形变峰值均超过3mm，已能区分局部形变，无需改成双anchor重跑。这是隔离试验的支撑条件，不是产品约束，也没有改软硬参数。

|shape|anchor索引与坐标m|grab索引与坐标m|最大跟随误差|边界形变峰值|松手前0.25s到末0.25s速度均值|同期形变峰值|最小单元面积比|
|---|---|---|---:|---:|---|---|---:|
|round|92，`[0.265421,-0.495562]`|47，`[0.275273,-0.102514]`|2.15e-8m|3.398mm|0.02096到0.007652m/s|3.398到2.007mm|0.788|
|treble|88，`[0.126585,-0.450326]`|43，`[0.359584,-0.070536]`|1.47e-8m|3.129mm|0.01941到0.005085m/s|3.129到1.120mm|0.879|

两条轨迹均运行165步，0边界真交叉、0三角反向。round末帧边界形变为1.200mm，treble为0.598mm；速度均值相对前0.25s分别下降63.5%和73.8%，形变峰值分别下降40.9%和64.2%。treble孔面积从0.000705935m²变到拖拽末0.000676452m²，松手1s后回到0.000706861m²。neck、孔、压力和单元面积比的完整时序在CSV。

这两条隔离轨迹证明该方向下存在局部软弹形变、抓取跟随和松手后总体衰减，但只覆盖一个20mm方向、固定单点、无重力且无接触，不构成完整手感或产品验收。没有要求每帧能量、速度或形变单调。

## 文件

`preflight/`保存4条预检，根目录CSV、SVG、摘要与`manifest.json`保存原12场景，`anchored-drag/`保存2条固定对侧轨迹及`inputs.json`。`run.log`记录三段控制流。上一候选仍完整保存在`../candidate-normal-slack/`，未覆盖。
