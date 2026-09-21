# 真实资产短原型baseline

日期：2026-09-21。前置commit：`c89166f3e83fee29bf457084d44df804653d0665`。命令：`bash data/investigations/rehaul-2026-09/behavior-prototype/run.sh`。脚本墙钟约11.7s，包含2次`swiftc -O`、内核测试、指标自检和12个短场景。本目录是本轮固定单组参数baseline，后续反事实不得覆盖这些文件。

## 输入

|shape|顶点|外环|孔|乳胶总质量|deflated/normal/max净面积m²|root/lip/knot节点|
|---|---:|---:|---:|---:|---|---|
|round|96|1|0|0.0028kg|0.00398915/0.07353616/0.12951446|`[93,2]`/`[95,0]`/`[94,1]`|
|treble|144|1|1|0.0028kg|0.00394338/0.07316365/0.12633764|`[93,2]`/`[95,0]`/`[94,1]`|

六个三态输入均为0个非邻边真交叉。材料边、角约束和独立结口约束不存在零长输入：round最短材料静息边0.9952mm、最短角双边长3.8483mm、结口宽17.8984mm；treble分别为0.2491mm、1.0885mm、13.4300mm。气体质量未接入，本轮只使用0.0028kg乳胶质量。

## 量具与负向控制

内核13项0失败。适配和指标7项0失败，其中5项故意坏实现均被检出：忽略treble真实孔会多算0.000705935m²材料面积；蝴蝶结轮廓检出1个真交叉；纯刚体平移旋转的去刚体形变为1.57e-16m；单点20mm局部位移仍保留7.12mm形变RMS；局部速度反例的去刚体运动RMS为0.3953m/s。内核自己的面积梯度反转负向控制使12项中的3项真实断言失败；非环结口塌缩和角短臂修正前13项中1项失败，修正后13/13通过。

## 结果

12个场景中4个执行到末帧，8个明确失败。「执行到末帧」只描述控制流，不表示行为通过。

|shape|场景|首个失败帧|失败事实|
|---|---|---:|---|
|round|inflation-cycle|1|新增26个非邻边真交叉，`invalidTopology`|
|round|ground-drag-release|61|60帧落地静置后首个抓取帧新增4个真交叉，`invalidTopology`|
|round|deflated-ground-idle|7|新增2个真交叉，`invalidTopology`|
|treble|static-normal|1|无外力首帧新增3个真交叉，`invalidTopology`|
|treble|static-max|1|无外力首帧新增2个真交叉，`invalidTopology`|
|treble|inflation-cycle|1|新增97个真交叉，`invalidTopology`|
|treble|ground-drag-release|1|尚未开始抓取即新增3个真交叉，`invalidTopology`|
|treble|deflated-ground-idle|8|新增2个真交叉，`invalidTopology`|

每个失败摘要保存首个失败帧、最多12组相交边编号及四个端点的世界坐标。交叉由独立proper-segment检查确认，不只是内核`geometryTolerance`近触判定。失败后整条轨迹停止；normal到max颈长宽、拖拽局部形变、松手衰减和静置衰减均标为`not-measured`，没有拿失败末态判通过。

round的static-normal和static-max虽执行60步，但去刚体轮廓漂移峰值分别为71.3mm和95.1mm，末态颈根宽分别由11.5mm增至41.2mm、由18.7mm增至47.9mm，最大边应变诊断分别为14.9和21.7。该结果是观感失败证据。静态输入初始面积等于面积目标，面积压力为0，但使用legacy资产的未拉伸边长会带入预张力，因此这些场景不是静态力平衡测试。

当前内核没有独立材料最大伸展约束，以上`maxEdgeStrain`只能作为缺陷诊断。不能因为面积保持或求解耗时低就接受高应变形态。

321个实际完成的小步耗时中位65.0us、p99为133.0us、最大160.0us。失败步都完成1个小步后由拓扑检查停止，成本按`substepsCompleted=1`计算，没有除以固定2而低报。

## 文件

`asset-inputs.json`保存三态尺寸、质量、节点映射、起点交叉和最短约束长度。`manifest.json`汇总场景状态及首个交叉坐标。每个场景的CSV保存逐帧面积、颈长宽、去刚体形变、跟随误差、运动衰减、交叉、成本和失败状态；SVG保存起点、关键点或首个失败帧。`kernel-tests.txt`与`metric-self-check.json`分别保存内核测试和量具负向控制结果。
