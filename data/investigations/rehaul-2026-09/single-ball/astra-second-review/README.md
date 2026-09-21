# 第二份升级包只读复核

2026-09-21，main起点`a1e64bd`。本轮没有运行构建、测试或物理探针；下面数值来自Fable已归档的原始结果，源码按可解析的提交`5698a1f`读取。原`/private/tmp/balloon-u3/integration`本轮已不存在，不能再把它写成当前可用的工作入口；分支提交仍可供恢复。本轮没有清理/tmp。

裁决见`docs/handoff/astra-v2-decision-2026-09-21.md`，候选设计见`docs/physics-v2-behavior-model.md`。主代理负责模型判断，Sol独立核对提交与成本，Terra独立核对资产能力。

## 提交行为

|事实|源码或原始证据|
|---|---|
|拒收保留预测点y，而非起点x_n|`5698a1f:Sources/BalloonCore/UnifiedDriver.swift:8-22,74-79`；`UnifiedWorldDriver.swift:255-270`|
|气体先更新，随后预测与求解，最后速度回算；拒收没有回滚这些步骤|同提交`PhysicsWorld.swift:2467-2477,2509-2514,2529-2534,2591-2599`；`SoftBalloon.swift:1635-1671,1915-1924`|
|bestIterate仅以离开起点为提交依据，没有残差或穿透门|同提交`UnifiedWorldDriver.swift:260-269`|
|93.8%为round全长再充气的converged比例1800/1920；实际提交1920/1920|`u6b-dynamics/README.md:232-244`|
|严格全长round再充气提交1/1920；README较早并列表用的是20帧先导1/80，不能混表|同README第248到285行|
|best再充气最大违约round0.378mm、treble0.479mm，约高于0.03mm门一个数量级|`u6b-dynamics/round-best-full/unified-best-S457.json`、`treble-best-full/unified-best-S457.json`；同提交`UnifiedWorldDriver.swift:247-253`|
|当前检查落点自交，不等于路径CCD；起点折叠还会绕过该落点检查|同提交`UnifiedContactRows.swift:111-151`、`UnifiedWorldDriver.swift:229-244`|
|候选仅帧首生成，大修正刷新尚无保证；求解后结口投影仍可改最终位置|同提交`UnifiedDriver.swift:48-50`、`PhysicsWorld.swift:2562-2572`|

拒收的逐步反馈机制是代码支持的推断，不冒称完成了固定状态的因果实验。两种策略很快进入不同状态轨迹，气体更新也会读取不同几何，不能把其后收敛率差解释为「同一输入下求解器变好」。现有单球结果不能外推为多球接触已正确。

## 成本口径

来源`u6b-dynamics/README.md:33-65,91-103,226-288,306-376`及同目录JSON/日志。机器Apple M5、10核、16GB、Swift6.3.3 arm64；探针由`swiftc -O`编译。帧1/60s、每帧4个1/240s子步，maxOuter64、innerSweeps200、seed7，无重力与皮/嘴漏。日志显示机器非空载，并发负载约4.88到15.44，因此墙钟只是同批读数，不作稳定产品性能结论。

|形状/策略|再充气求解中位|极限段求解中位|记录范围|
|---|---:|---:|---|
|round严格|3.760s/子步|9.509s/子步|全长有产出|
|treble严格|18.097s/子步|71.134s/子步|仅120/60/60帧短跑；全长中断且无产出|
|round bestIterate|0.484s/子步|0.538s/子步|全长有产出|
|treble bestIterate|0.203s/子步|0.340s/子步|全长有产出|

这是不同轨迹的代价，不能当成同状态算法加速比。即便best轨迹也未提供可实时运行的证据，因此不因其多数子步收敛就继续投入旧全局求解器优化。

## 颈与形态

数值依据为`u6c-neck/README.md`及其`trajectory/`。round颈长增加470%而根宽减少80%，以及拟合半径与真实根宽读数背离，支持「该半径不适合直接表示颈宽」。厚度标定的负解只说明当前模型与目标下该单参数无解，不说明现实气球不能鼓颈。

主代理查看了`u6c-neck/png/static-vs-legacy-round-normal.png`和`static-vs-legacy-round-max.png`。图中尖颈和不理想轮廓可见，但左侧准静态与右侧legacy充气第30帧的条件不同；图像不能单独隔离深度、形态刚度与参考标定的因果。停止该组合路线依据是多个已发生的表示与成本问题，非宣称唯一物理成因已证实。

## 自定义资产

现成能力定位：`Sources/BalloonMeshKit/MeshTypes.swift:4,31`提供外环、孔与气嘴输入；`Triangulator.swift:38,69`构网格；`Sources/balloonc/SVGOutline.swift:56,84,174-191`提供受限SVG path与transform解析及主体/孔/结口选择；`Sources/BalloonCore/BalloonRenderMesh.swift:3`与`BalloonMeshBuffers.swift:47`提供运行网格。

当前SVG不等于通用SVG解释器：选最大填充path作为主体，内部子环作孔，其他小path可能当结口装饰。`Partitioner.swift:127,433`的环形扇区仅以第一个孔分区，多孔并不因此得到可信腔划分。没有PNG轮廓提取、用户控制点编辑器或自动恢复真实3D物性的现成路径。

自交轮廓、多块不相连主体、孔相交与细分支是用户导入确实可产生的问题，影响几何语义，需要预览及修改入口。该判断不扩展为安全框架或任意SVG兼容承诺。后续可选功能从单主体SVG、简单孔和透明PNG起步；先验内核，再开发编辑器。

## 外部方法依据

- [XPBD作者论文](https://matthias-research.github.io/pages/publications/XPBD.pdf)：提供带柔度的局部位置约束与乘子，不证明本项目既有形态、接触或成本已经达标。
- [Small Steps作者论文](https://matthias-research.github.io/pages/publications/smallsteps.pdf)：支持对小子步与少轮迭代进行有界验证，不直接搬用论文的场景耗时或推荐子步数。

仅据上述资料选择下一原型，没有参数扫描、新增哈希、修改测试门或性能实测。
