# f120颈部轴向虚功静态诊断

来源固定在提交`d4f684a553faeac702faded0a69072b0cbbd525d`，四条`round/treble × baseline/candidate`的240帧结果、材料域和驱动在[压力颈部原型目录](../candidate-pressure-neck-2026-09-23/README.md)。本目录仅从保存帧读取，不运行动态、不改Kernel、不改资产或材料参数。[诊断脚本](diagnose.py)输出[逐项原始结果](diagnosis.json)，从仓库根目录运行`python3 data/investigations/rehaul-2026-09/behavior-prototype/neck-axial-work-diagnosis/diagnose.py`。帧数据的`positionsMeters`只保存于指定帧，所以能检查f120能量导数，不能从这里推断逐帧速度。

## 保持段是否还在变化

驱动在f61至f120保持最大fill，最后30帧定义为f91至f120（含端点）。下表的长度单位mm，`ΔL`及「各宽最大范围」单位nm；后者在root、25%、50%、75%、shoulder、knot、lip七处宽度的f91至f120范围中取最大，完整首尾变化与各自范围见[diagnosis.json](diagnosis.json)的`hold`字段。压力范围单位N/m。

|形状与材料|f0上颈L|f60 L|f91 L|f120 L|最后30帧ΔL|各宽最大范围|压力f91至f120范围|
|---|---:|---:|---:|---:|---:|---:|---:|
|round基线|38.428136|36.134780|36.136091|36.136091|-0.0029|0.0110|3.35e-9|
|round候选|38.428136|38.561104|38.563732|38.563732|-0.00014|0.0123|8.78e-9|
|treble基线|14.894734|13.697931|13.697353|13.697353|+0.0707|0.7911|8.19e-7|
|treble候选|14.894734|14.025668|14.025615|14.025615|+0.1413|0.7652|8.83e-7|

treble候选从f0到f120缩短约`0.869119mm`，但f91至f120的上颈长度只变`0.1413nm`，七处宽度的最大范围小于`0.766nm`，压力范围小于`8.84e-7N/m`。可判断所报缩短在本轮最大fill保持段的这些观测量上已近乎不变，而不是仍明显持续缩短；没有逐帧速度，不能称全状态平衡。候选相对于同帧基线的f120长度仍多`0.328262mm`，这与候选相对自身f0仍缩短是不同对照。

## 虚变形及能量口径

对每个f120状态，以当前root中点到当前shoulder中点的方向取单位外向轴`a`。在已保存[连通材料域](../candidate-pressure-neck-2026-09-23/build-domain.py)内，使用normal材料坐标的轴距`s`和该资产的肩距`L_s`，令材料节点权重`w=max(0,1-s/L_s)`；域外为0，全部六个nozzle节点为1。施加`x(ε)=x+εwa`，`ε`单位m。这里用`materialVertexQ>0`只判断节点是否在原连通材料域，不把已用于软化的smoothstep值当虚变形权重。root、knot、lip六点等量平移，横向宽度的一阶导数严格为0。其余截点沿用[驱动的固定材料边插值权重](../candidate-pressure-neck-2026-09-23/PressureNeckMain.swift#L225-L251)，上颈长沿root、25%、50%、75%、shoulder五个中点的折线累加。肩截点落在跨域界的离散边上，仍会略动，故实际`dL/dε`分别为round基线`0.978286`、round候选`0.978351`、treble基线`0.928525`、treble候选`0.928611`，均为正。下文统一除以这个实测解析长度导数，记`dE/dL`，正值阻碍此模式伸长，负值推动。

只算当前求解器同一标量能量的静态项：[Kernel.swift:2029-2044](../../../../../data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift#L2029-L2044)的边能为`EA/(2L0)·max(l-L0,0)^2`，knot跨边为双侧`EA(l-L0)^2/(2L0)`；[Kernel.swift:251-286](../../../../../data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift#L251-L286)的三角能为`μA0[0.5(shear1²+shear2²)+J-1-log(J)]`，`J>0`；[Kernel.swift:2106-2122](../../../../../data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift#L2106-L2122)的共享腔面积能为`(A-A_goal)^2/(2C_A)`，`C_A=5e-5m³/N`，所以其导数是`-p·dA/dL`。baseline的EA与μ来自[AssetAdapter.swift:84-88、132-211](../../../../../data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift#L84-L211)，candidate依[PressureNeckMain.swift:164-190](../candidate-pressure-neck-2026-09-23/PressureNeckMain.swift#L164-L190)只把原材料域内membrane边和不含knot/lip的三角同步减软。两者的normal参考边长、三角Dm和参考面积相同。此入口的`angleConstraints=[]`，共享腔不使用各三角面积约束能量；这里没有惯性、阻尼、重力或抓取能量，故结果是静态内力投影而非完整时间步目标函数。

按所有外环及孔环的非incident点边直接复核，四个f120状态与两档扰动`ε=1e-6m`、`5e-7m`均无低于`h=1e-5m`的活动接触项；最小距离在round约`2.86mm`、treble约`1.10mm`，因此本次接触能及方向导数为0。四状态和两档扰动的三角`J`均为正，中心差分对各非零解析能量导数的最大绝对误差为`1.57e-8N`，对`dL/dε`的最大差异为`1.80e-10`，见[原始结果](diagnosis.json)。这核对了同一能量的导数，没有把PSD求解近似或速度项混入。

## f120分项结果

下表全部为`dE/dL`，单位N；「边」是受该虚模式影响的membrane边，「三角」是受影响的compressionResistant三角。其它membrane边、五条末端neck边和knot跨边对此模式的一阶贡献均为0。总和接近0是当前保存状态沿这个局部方向的投影结果，不是独立平衡证明。

|形状与材料|压力面积|边拉伸|三角compressionResistant|总和|
|---|---:|---:|---:|---:|
|round基线|-1.696882|+1.863175|-0.166293|-2.28e-10|
|round候选|-1.973633|+2.021547|-0.047914|+1.91e-10|
|treble基线|-1.123356|+1.287838|-0.164482|+5.03e-8|
|treble候选|-1.208437|+1.285266|-0.076829|+2.36e-8|

在此定义明确的轴向虚模式上，四状态的主要正向阻力都来自边拉伸，压力面积项推动伸长，三角项也以较小负值推动伸长；treble候选不是「三角抗拉伸项直接压回颈长」的读数。候选将treble三角助推的绝对值从`0.164482N`降到`0.076829N`，同时压力助推增大，而边阻力几乎不变；这些项在f120重新相抵。此分解只针对当前局部虚模式及已保存状态，不能单凭它判定从f0缩短的唯一动力学原因，也不能把减软边或删边当作已验收的修正。

虚模式串扰：[原始结果](diagnosis.json)同时给出所有宽度的`dW/dε`。除六点root/knot/lip的`dW/dL=0`外，候选round的shoulder宽度`dW/dL=-0.000040`，候选treble的25%、50%、75%、shoulder分别为`0.005813`、`0.005621`、`0.005512`、`0.005072`。这些值是材料截点插值随邻近节点平移产生的很小横向串扰；报告长度已按实际`dL/dε`归一化，没有假定肩完全固定。
