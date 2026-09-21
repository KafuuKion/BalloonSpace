# 局部三角面积驱动候选

日期：2026-09-21

本候选接入kernel提交`950c1b9`（当前分支cherry-pick为`ee6f60e`）。它删除全局边界面积投影，为每个真实材料三角增加一个局部signed area约束。每个cell的deflated、normal、max目标直接取三态真实材料位置；normal面积权重`w_t=A_t(normal)/sum(A(normal))`，compliance为`areaCompliance*w_t`。原triangle shear、tension-only边、双向knot、2.8g三角面积质量分配、`dt=1/120s`、2个substep和每substep8次iteration均不变，没有叠加全局area行。

round有324个粒子、97条distance、550个triangle shear和550个triangle area约束。treble有382个粒子、145条distance、620个triangle shear和620个triangle area约束。三态局部目标分别求和回原`FillCurve`净面积，adapter检查误差不超过1e-10m²。两形状构造与首步均以`swiftc -warnings-as-errors -O`成功编译；接入后的Kernel定向测试18/18通过，原始输出见`kernel-tests.log`。

## 首步门结果

输入与上一候选原inflation首步相同：真实deflated初态、fill从0跳到`0.5/60`、无重力、无ground。先只运行round和treble各一步。规则是任一形状失败便停止，不运行原12场景或2条隔离拖拽。

|形状|结果|完成substep|`min detF`|反向三角|边界真交叉|边界最大位移|内点最大位移|面积残差|总本构压力|加权solver压力|局部本构压力范围|局部solver压力范围|
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|round|无failure|2|0.0402595|0|0|6.43981mm|4.75051mm|-7.96839e-5m²|1.59368N/m|0.0631439N/m|-8.58396到29.0301N/m|-0.518668到0.914304N/m|
|treble|`invalidTopology`|1|-0.204084|13|28|3.93984mm|2.71896mm|-0.000387066m²|7.74132N/m|0.580254N/m|-17.0751到398.770N/m|-0.104273到2.52195N/m|

round首步的neck轴长从4.17744mm变为4.26450mm，root宽从11.3473mm变为10.5839mm，lip宽从11.1469mm变为11.2685mm。它只证明首步拓扑有效，不构成完整充气或手感通过。

treble失败步的neck和孔只作为失败状态证据，不用于行为判定：轴长7.00186mm变为6.89661mm，root宽7.76636mm变为7.69094mm，lip宽11.9186mm变为12.2922mm；孔面积从3.71787e-5m²缩到6.80199e-7m²。该步已有13个反向三角和28个边界真交叉，不能把这些末态数字称为有效形态。

单步实测成本为round0.737ms、treble0.471ms。treble只完成1个substep，且两者各只有1步，因此这些数字只保留为运行记录，不作为稳定成本比较。

## treble首坏阶段

标准`step`只在substep末检查拓扑。为定位首坏，scratch复制同一Kernel后逐阶段检查，并在每个局部area row后检查一次。首个非法状态出现在substep0、iteration0、triangle-area约束144刚完成后。当时0条边界真交叉，`min detF=-0.0100153`，最小shape三角为113；边界和内点最大位移分别为1.35517mm与0.979541mm。首坏全顶点保存在`treble-first-bad-stage.json`，没有继续积分。

离线局部几何复算见`first-bad-cell.json`：

|对象|顶点|区域|初始signed area|首帧目标area|row144后signed area|
|---|---|---|---:|---:|---:|
|area row144|73、192、199|73是外环主体边界，192和199是材料内点；均非neck、knot或孔环|4.83538e-6m²|6.27269e-6m²|6.61740e-6m²|
|被翻坏的shape三角113|73、74、191|73和74是外环主体边界，191是材料内点；均非neck、knot或孔环|1.60536e-6m²|不适用|-2.95972e-7m²|

两三角只共享节点73，不共享边。row144的normal权重为0.001244799，三态面积为4.83538e-6、9.10740e-5、1.57330e-4m²。其三个节点质量分别为3.32783e-6、8.66327e-6、8.85250e-6kg，从初始到首坏行后的位移分别为1.26944、0.502391、0.326674mm。row144自身目标为正，求解后自身仍为正，但经共享节点73把邻接shape三角113翻面。这排除「row144目标符号直接错误」这一种解释，不足以单独判定下一种模型结构。

逐行诊断没有保存row144投影前的全顶点，因此精确投影前area未量。初始area和row144后area不能替代该值。

## 结论边界

代码确认：局部三角面积约束取真实三态目标，局部row直接作用于各三角的3个节点，kernel的全局面积行已删除。实测：round首步有效，treble在首个substep首个iteration的row144后翻坏只共享一点的邻接shape三角113。推断：局部面积目标解决了旧全局area只推边界的问题，但当前按三角逐行的Gauss-Seidel投影仍会在treble细网格中通过共享点产生局部翻面。未验证：没有判断这是约束离散、求解顺序、compliance分配或积分预算中的哪一项；没有重跑12场景、拖拽、长期fill0、ground、碰撞或CCD；没有调整参数。

检查能检出的错误与失败动作：三态局部面积和不等于真实净面积时停止构造，防止cell目标漏算孔或材料；首步出现任一反向、边界真交叉或Kernel failure时停止扩场景并定位第一个坏stage；局部乘子数量与area约束数量不同时停止压力判读。当前目标求和与乘子数量检查通过，treble首步拓扑检查失败，因此按门停止。
