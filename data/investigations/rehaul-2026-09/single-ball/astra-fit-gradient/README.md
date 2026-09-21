# U3d相似拟合精确梯度

本调查分支为`codex/unified-fit-gradient`，起点`7b824f7dfd502eb06bd8616417ebed3b676e8e93`。它只修正统一求解原型中旋转体材料、环向和干气能量的解析梯度，不接产品默认路径，不调整深度、形态、张紧距离曲率或求解器参数。

## 环境

- 机器：MacBook Air，Apple M5，10核（4性能核、6能效核），16GB内存
- 系统：macOS26.5.1，Build25F80
- Swift：Apple Swift6.3.3，arm64
- 测试：SwiftPM debug，独立scratch`/private/tmp/balloon-fit-gradient-build`
- 探针：`swiftc -O`，产物在`/private/tmp/balloon-fit-gradient-ae`与`/private/tmp/balloon-fit-gradient-onestep`

## 已证明的失败与修正

旧实现把每次相似拟合得到的中轴当常量求导，再用非势能守恒行扣除合力和合力矩。这样`energy(x)`与`appendRows(x)`不是同一函数的一阶导。改前同一套9项`UnifiedEnergyTests`执行9项，2个方法共18个断言失败。12组逐坐标有限差分中，round误差最高4.660%，treble误差最高12.849%；统一缩放方向上round误差最高4.492%，treble误差最高20.063%。原始输出见[`red.log`](red.log)。[`red-sandbox-blocked.log`](red-sandbox-blocked.log)只是首次构建被模块缓存权限阻止，不算红测。

修正把相似拟合写成`m_i=c+a q_i+b Jq_i`。对中轴梯度`f_i=∂E/∂m_i`按簇聚合`F=Σf_i`、`A=Σf_i·q_i`、`B=Σf_i·Jq_i`，再给顶点`j`增加`w_j/M F+w_j/Q(r_j A+Jr_j B)`。材料长度的直接导数和体积的相邻弧元导数仍直接作用在位置上，只有半径、中轴方向相关部分传入拟合链；旧`appendConservationRows`删除。退化fit沿用原分支：无法建立簇的固定中轴导数为0，尺度退化时只传质心平移导数。

改后完整同套9项执行9项0失败，见[`green.log`](green.log)。随后只改测试名称、输出行规模和过时注释，产品代码未再变化；直接受影响的3项再跑3项0失败，见[`green-gradient-detail.log`](green-gradient-detail.log)。逐坐标有限差分的12组相对误差最大为treble放空材料`4.798e-7`，统一缩放6组最大为treble材料`2.452e-8`，平移与转动方向最大绝对差`2.274e-7`，均通过`1e-6`门。

红绿使用同一个产品调用入口与同一断言：

```bash
swift test --scratch-path /private/tmp/balloon-fit-gradient-build --filter UnifiedEnergyTests
swift test --scratch-path /private/tmp/balloon-fit-gradient-build --filter 'UnifiedEnergyTests/testRevolution'
```

## 行规模

精确链式梯度会把单条半径或深度行连接到同簇顶点，当前求解器看到的是稠密行。下表取固定非均匀扰动后的能量测试读数，`J项`按非零二维Jacobian向量计。

|形状/状态|能量|行数|J项|最大行宽|
|---|---|---:|---:|---:|
|round/standard|material|191|8596|96|
|round/standard|hoop|94|8304|92|
|round/standard|gas|1|96|96|
|round/deflated|material|150|4906|96|
|round/deflated|hoop|48|4158|92|
|round/deflated|gas|1|96|96|
|treble/standard|material|287|19780|144|
|treble/standard|hoop|143|19350|140|
|treble/standard|gas|1|144|144|
|treble/deflated|material|217|10110|144|
|treble/deflated|hoop|73|9952|140|
|treble/deflated|gas|1|144|144|

## legacy A到E门禁

命令：

```bash
python3 scripts/dev/amalgamate.py -o /private/tmp/balloon-fit-gradient-ae/amalgam.swift
swiftc -O /private/tmp/balloon-fit-gradient-ae/amalgam.swift -o /private/tmp/balloon-fit-gradient-ae/harness
/private/tmp/balloon-fit-gradient-ae/harness A B C D E --time > legacy-gate/swift-reference-run.json
python3 scripts/dev/compare_reference.py legacy-gate/swift-reference-run.json -o legacy-gate/p1-reference-comparison.md
```

`compare_reference.py`返回`failures=0`，报告与U4既有报告逐字相同。项目历史把这组门禁称为「68项」，当前脚本生成的Markdown实际有67个指标行；本次没有改脚本或口径。剔除顶层`elapsedSeconds`后，紧凑JSON的md5为`5f3d81379cfd2a76207b7d702f27de96`，默认分隔符JSON的md5为`bdcf5a12deee0385682f45ed7305dacd`，两者均与既定值一致。原始JSON、对照表、md5、编译与运行输出在[`legacy-gate/`](legacy-gate/)。这项只检测本次Core改动是否污染默认legacy路径，失败才需要回查越界调用。

## 单步静态诊断

[`one_step_main.swift`](one_step_main.swift)给round与treble各构造一个标准态、无外力、无墙和无自接触的真实统一能量子步，装配顺序与`UnifiedWorldDriver`相同。两例都用`dt=1/240s`、`maxOuter=8`、PCG上限200，没有继续松弛或扫参数。

|形状|Phi前|Phi后|变化|原始梯度最大分量前/后N|求解器末残差N|收敛门N|违约前/后m|活动行最大数|结果|求解耗时|行数前/后|非零J项前/后|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
|round|3228.498569|3228.276443|-0.222127|15.5872/0.166684|0.166684|1.451e-5|0/0|0|8外层后`maxOuterReached`|22.32ms|787/828|18412/18514|
|treble|1879.036322|1876.196472|-2.839850|49.9077/5842.3051|5842.3051|9.286e-6|0/0|0|8外层后`maxOuterReached`|78.24ms|1092/1126|41119/41212|

初末原始残差都按`Phi`梯度各坐标分量绝对值的最大值计算。求解器末残差另列，因为一般情况下它还会扣上一轮线性化的约束反力。本次两例虽各有96或144条材料单向行，但违约与活动行最大数均为0，所以求解器末残差与原始末梯度相同。两例的Phi都下降，线性相对残差均低于`1e-8`，没有梯度回退；但都未达到真实力平衡门，treble候选的原始末梯度为5842N。精确梯度修正本身不能证明当前单球模型或收敛已经可用。该诊断没有墙、接触、抓取，也没有跑完整S3或3000次松弛。原始JSON、编译与运行输出在[`one-step/`](one-step/)。

## 边界

本次修正只使公开能量与行梯度一致。现有二次子问题仍没有张紧距离项的横向几何曲率；精确fit也使材料和环向行变稠密，真实成本需要后续求解器设计处理。本次没有把这一性能候选混入，也没有据单步失败调整物理参数、容差或提交策略。
