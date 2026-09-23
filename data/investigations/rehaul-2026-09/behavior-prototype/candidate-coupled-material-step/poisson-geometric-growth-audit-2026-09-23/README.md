# Poisson几何生长的圆环解析审查

日期：2026-09-23。源码与资产基线：`f279595a99c611cf1d79fde4309cc6bd318db142`。范围仅为现有treble、donut资产读取和等面积圆环的解析、常微分方程积分。没有求解真实资产上的Poisson方程，没有运行Kernel动力学、生成器或七形状扩测，也没有修改产品源码或资产。

## 判定

对带孔形状，原样使用「所有自由主体边界φ=0、v=-∇φ」不能作为保持孔拓扑的通用normal→max参考生成规则。它在圆环的初始方向符合「外边界外扩、内边界缩孔」，但按现有资产的normal与max净面积比例推进时，treble等面积圆环的孔在目标对数面积行程的9.97%处闭合，donut为47.43%。这是圆环解析解的拓扑奇点，不是网格精度或时间步问题。等面积圆环不是原多边形的仿真，不能声称真实treble或donut一定在同一进度闭孔；圆环本身已构成原样规则在保孔要求下的反例。这里不增加孔面积约束、位移帽或形状专用参数。

## 方程与计算口径

半径为`a<r<R`的圆环取`φ=-r²/4+C log(r)+D`、`C=(R²-a²)/(4 log(R/a))`，用`φ(a)=φ(R)=0`定出`D`。`v=-∇φ`给出`dR/ds=R/2-C/R`、`da/ds=a/2-C/a`。初始两例的外半径导数均为正、内半径导数均为负。光滑且边界未相交期间，`div v=1`，故净面积`A(s)=A(0)exp(s)`。令`q=a²/R²=A_hole/A_outer`，则`dq/ds=-(1-q)²/log(1/q)`；积分至`q=0`得`S_close=-q₀log(q₀)/(1-q₀)-log(1-q₀)`。独立换元`Q=a²/(R²-a²)=A_hole/A_material`则有`Q'=-1/log(1+1/Q)`、`S_close=(Q₀+1)log(Q₀+1)-Q₀log(Q₀)`，脚本逐例核对两公式相等。圆盘特例`φ=(R²-r²)/4`、`R'=R/2`，确实均匀放大。环孔在`a→0`时失去原有边界对应，不能用面积公式继续冒称同拓扑max帧。

数据口径：从`Resources/meshes/treble.balloonmesh`与`Resources/meshes/donut.balloonmesh`的`keyframes.standard/max`读取外环和孔环，用鞋带公式计算面积。等面积圆环只保持初始外环面积、孔面积以及max净面积目标，不保持实际外形、气嘴或局部厚度。资产的outer环包含六个气嘴顶点，因此等面积半径并非「去气嘴的主体半径」。源码为[audit-annulus.py](audit-annulus.py)，完整输入派生数值、积分中间点和误差为[equivalent-annuli.json](equivalent-annuli.json)。重算命令：`PYTHONDONTWRITEBYTECODE=1 python3 data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/poisson-geometric-growth-audit-2026-09-23/audit-annulus.py`。

|资产来源及等面积圆环诊断|treble|donut|
|---|---:|---:|
|资产normal净面积，m²|0.07316364647|0.07342596187|
|资产raw max净面积，m²|0.12633764217|0.12672704680|
|目标`log(Amax/Anormal)`|0.5462593581|0.5457579587|
|等面积圆环初始`R/a`，mm|153.341/14.990|158.148/40.480|
|初始`dR/ds`与`da/ds`，mm|+60.342/-159.539|+51.962/-85.683|
|解析孔闭合`s`|0.05447411573|0.25884805640|
|闭合占目标对数面积行程|9.972%|47.429%|
|孔闭合时净面积相对normal|1.055985|1.295437|
|真实资产raw max孔面积相对normal|1.726|1.725|

`audit-annulus.py`还直接用RK4积分所列`R,a`方程，接近`a=0`后用解析剩余时间定位奇点，避免跨过零半径。数值与解析闭孔`s`之差在两例均小于`1.55e-9`，积分到奇点附近的面积指数律最大相对误差小于`1.3e-10`。这验证了圆环计算，不验证真实多边形上的场或演化。现有raw max孔面积在两资产中均扩大，属于已有参考帧的事实，并非本候选的预测。

## 与现有资产生成接口的边界

|已核对事实|代码或资产入口|对该候选的限制|
|---|---|---|
|输入有外环、孔环和气嘴基点/朝向/可选宽度；划分时外环96点、孔48点，气嘴占外环六点，lip、knot、root有稳定索引。两资产各144边界点，treble是单blob腔，donut是六ringSector腔。|`Sources/BalloonMeshKit/MeshTypes.swift:4-28`、`Partitioner.swift:84-107`；两份`.balloonmesh`的`loops/nozzle/chambers`|真实域不是无气嘴圆环。若对整外环直接施Dirichlet条件，气嘴六点也会随法线场移动；若「自由主体」意图排除气嘴，尚缺气嘴根、结、唇与自由边界交界处的边界条件和点对应规则。|
|气嘴根、结、唇由轮廓基点、朝向、宽度和长度合成，不是Poisson场中的天然特殊点。|`Sources/BalloonMeshKit/NozzleSynthesis.swift:35-90`|需要明确哪些已有作者语义在normal→max时应保留；本审查不替它指定新边界规则。|
|资产管线顺序为划分→三帧→面积表→内部三角化。当前max由旧气体/SoftBalloon逐子步生成，包含气嘴打开和局部颈根平滑；normal直接是`plan.positions`。|`Sources/BalloonMeshKit/MeshPipeline.swift:11-24`、`KeyframeGenerator.swift:61-84,387-391`|当前生成max时尚无管线产出的内部三角网，不能直接调用现有网格完成Poisson求解。生成场、运输边界与内部点、检查每帧拓扑都属于以后实现，不在本次审查内。|
|现有内部网格基于normal轮廓生成Steiner点、约束三角形和插值权重；未提供Poisson场求解或随边界演化时的正Jacobian保证。|`Sources/BalloonMeshKit/Triangulator.swift:186-255`|纵然圆环解析可行段存在，实际资产还需独立证明形态、边界点和三角形在整个路径中的有效对应。|
|deflated是按区域`1/λ_std`收缩、气嘴局部处理并松弛，独立于max生成；面积表对同一顶点索引的三态线性插值并检查各区域面积单调。|`Sources/BalloonMeshKit/KeyframeGenerator.swift:91-175,387-425`|该Poisson方案只给normal→max，未定义deflated。孔在max前闭合时，三态共拓扑与插值输入本身失效，不能靠面积表继续。|

推断：在窄杆上，Poisson解可能产生与局部宽度相关的法向速度，但本次没有求真实域的φ、边界速度或网格有效性，不能据圆环结果声称窄颈改善。若后续作者规则仍要求孔保留至现有max净面积，必须先重新定义几何条件；原样全自由边界规则已不满足这一要求。
