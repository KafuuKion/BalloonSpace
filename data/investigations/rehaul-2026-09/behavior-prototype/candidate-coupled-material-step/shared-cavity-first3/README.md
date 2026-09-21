# sharedCavity充气前三帧A/B

日期：2026-09-21

本实验用同一真实round/treble资产、deflated初态、共同`X(fill)`、材料、质量和固定预算，分别运行`.localCells`与`.sharedCavity`。fill依次为0.008333、0.016667、0.025。sharedCavity移除局部area rows，以全腔净面积rank-one项施力；`constitutivePressure2D=(A_goal-A)/alphaA`在该模式下是实际全腔2D压力。`solverAreaPressureAvailable`仍为false。

一行复跑命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-shared-cavity-first3.sh
```

|模式|形状|帧|结果|面积目标m²|实际面积m²|残差m²|全腔p N/m|真交叉|反向|相对当前X最小detF|边界形变mm|neck root/axis mm|墙钟ms|
|---|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|localCells|round|3|`converged`|0.005400323|0.005424767|2.44441e-5|不适用，字段仅聚合残差诊断|0|0|0.999775|0.115|11.430/4.137|7.456|
|sharedCavity|round|3|`converged`|0.005400323|0.005422512|2.21891e-5|-0.443783|0|0|0.977877|0.183|11.413/4.204|6.465|
|localCells|treble|2|`converged`|0.004854558|0.004879305|2.47470e-5|不适用，字段仅聚合残差诊断|0|0|1.000136|0.281|7.804/6.886|7.310|
|sharedCavity|treble|1|`converged`|0.004386931|0.004396935|1.00034e-5|-0.200069|0|0|0.812062|1.071|8.001/7.191|6.156|
|sharedCavity|treble|2|`invalidTopology`，failure=`invalidTopology`，仅完成1个substep|0.004854558|0.004836440|-1.81179e-5|0.362357|2|0|0.684256|2.030|8.113/7.240|3.934|

代码确认：sharedCavity的面积目标仍取共同X；压力值按同一目标和实际净面积计算。实测：round完成3帧，无交叉或反向。treble第1帧已从localCells的相对当前X最小detF0.991683降到0.812062、边界形变从0.397mm增至1.071mm；第2帧在第1个substep后出现2组真实非邻边界交叉并返回`invalidTopology`，材料三角仍无反向。0反向不能自动代表边界接触合法，失败轨迹没有继续到第3帧。

结论仅限这个反例：共享全腔rank-one压力没有通过treble真实孔/边界几何的充气第2帧。现有数据尚未区分缺少边界接触处理与压力/材料定义异常，不能仅凭该失败判全腔压力定义错误。按预设门停止，本批没有运行localCells/sharedCavity径向拖拽A/B，也没有扫参数、加孔径帽、接触或其他补丁。共同X仍直接改变颈参考度量，所以即使round前三帧有实际共享压力，现有neck root/axis变化也不满足用户颈压力验收。

经授权的同场景坐标补测见`crossing-replay/`。两对交叉均位于outer主体三叶交界凹口，不在孔环、neck或knot；上一已接受帧两对边的最短距离为1.477mm和1.452mm。本帧4个有向叉积在两对中均严格异号，确认是proper crossings，不是epsilon、共线接触或当前长度/面积共用`geometryTolerance`造成的假阳性。补测和原跑的面积、min detF及失败状态只差约1e-14至1e-17的舍入量。

![treble sharedCavity交叉前后](crossing-replay/crossing-comparison.png)

完整逐帧结果见`results.json`，运行输出见`run.log`。
