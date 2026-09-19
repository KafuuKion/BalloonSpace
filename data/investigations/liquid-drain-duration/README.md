# 液体排空时长：喷口面积倍率10实测

## 目的与口径

只量A2候选`GasNetwork.liquidOrificeAreaScale = 10.0`，不修改产品源码。七形状均走`liquid_main`的真实`PhysicsWorld`路径：标准态静置180帧，执行`.setGas(..., .liquidWater)`与`.openNozzle`，在700m高画板自由下落以隔离喷口触地。排空定义沿用决策220：剩余液体体积不超过初始值的2%。探针每0.1s采样，因此时长精度为0.1s。

本次没有继续扫11或12：倍率10已出现低于8s与远高于14s的真实结果，继续增大统一倍率只会让已经过快的单腔形状更快，而且不会同比加快donut的腔间输水。

## 复现命令

产品源码保持不变。先生成临时amalgam，再只在`/private/tmp`派生文件的入口前设置倍率：

```bash
mkdir -p /private/tmp/balloon-a2-probe
python3 scripts/dev/amalgamate.py --harness scripts/dev/liquid_main.swift -o /private/tmp/balloon-a2-probe/liquid-scale10.swift
perl -0pi -e 's/let liqArgs = Array\(CommandLine\.arguments\.dropFirst\(\)\)/GasNetwork.liquidOrificeAreaScale = 10.0\nlet liqArgs = Array(CommandLine.arguments.dropFirst())/' /private/tmp/balloon-a2-probe/liquid-scale10.swift
swiftc -O /private/tmp/balloon-a2-probe/liquid-scale10.swift -o /private/tmp/balloon-a2-probe/liquid-scale10
/private/tmp/balloon-a2-probe/liquid-scale10 --drain --seconds 20
/private/tmp/balloon-a2-probe/liquid-scale10 --drain donut --seconds 200
```

原始输出：[`raw/scale-10.txt`](raw/scale-10.txt)与[`raw/scale-10-donut-200s.txt`](raw/scale-10-donut-200s.txt)。`raw/scale-10-donut-60s.txt`保留了donut在60s仍未到2%的中间证据。

## 实测结果

| 形状 | 初始水量mL | 初始流量mL/s（倍率10） | 半排s | 排空s | 是否在8到14s |
|---|---:|---:|---:|---:|---|
| round | 14953.3 | 1596.7 | 6.40 | 11.80 | 是 |
| heart | 14924.0 | 1512.3 | 6.90 | 12.40 | 是 |
| bunny | 9341.1 | 2383.7 | 2.70 | 5.30 | 否，过快 |
| donut | 5902.9 | 1473.2 | 0.90 | 159.50 | 否，过慢 |
| rabbit-cookie | 10786.7 | 1014.4 | 5.50 | 10.70 | 是 |
| notes | 14833.5 | 1669.3 | 5.50 | 10.80 | 是 |
| treble | 14824.4 | 2386.3 | 3.10 | 6.00 | 否，过快 |

倍率10只有4/7形状进入8到14s。历史倍率1实测为round110.9、heart127.1、bunny52.1、donut78.4、rabbit-cookie103.6、notes107.8、treble57.5s（决策220）；这些是既有结果，不是本轮重跑。若排空时长仍按喷口面积倍率近似反比，倍率1下最快与最慢相差2.44倍，已经大于目标区间14/8=1.75倍，单一常量无法同时满足。本轮又发现donut不服从该反比关系：倍率从1增到10，反而从78.4s变成159.5s。因此现有证据足以否定继续盲扫11或12，但没有穷举所有倍率，不能表述成数学上证明任何全局倍率都不存在。

donut不是普通的「喷口还不够大」。20s时仍剩12.45%，60s时仍剩2.85%，159.5s才首次低于2%。`liquidOrificeAreaScale`只乘喷口出口面积（`GasNetwork.swift:683`）；donut其余扇区到气嘴腔的`transferLiquid`仍按喉道面积与液面高度差计算，未乘该倍率（`GasNetwork.swift:768-819`）。倍率10先抽空气嘴腔，随后总排空由腔间输水限制。继续增大11或12不会解决这条瓶颈。

## 统一归一化候选

单腔形状可按现有物理量计算每只球自己的倍率，不需要形状名称或逐形状常量：

```text
Q_physical = Cd * A_nozzle * sqrt(2 * dp_drive / rho)
scale_nozzle = V_liquid_initial / (tau * Q_physical)
```

其中`V_liquid_initial`、`A_nozzle`、`dp_drive`、`rho`与`Cd`均已在当前出流路径中，`tau`是统一目标特征时间，候选取10s。本次初态量代入后，六个单腔形状的倍率范围为3.92到10.63，而不是统一10。用倍率10的实测响应换算，预计2%排空为9.7到13.5s。这一段是运行候选前的推算；下节记录同一喷口归一化并把倍率同步用于腔间流动后的实际结果。

donut还需要对整条液体网络用同一时间尺度归一化：每条通向气嘴的link用「必须经过该link的上游液量÷当前托里拆利通量÷tau」得到面积倍率，并与喷口使用同一个`tau`。所需量已经存在于`transferLiquid`：各腔液量、link喉道截面、液面高度差与重力。这样按实际库存和水力通路归一化，不引入形状枚举常量。实施前应先做一个冻结donut状态的单候选探针，确认link倍率不会因瞬时零水头而失效；本轮没有实现或测试这一推测方案。

## Scratch候选：一次排水过程统一时间尺度

上节逐link候选没有实施。它在有环图中没有唯一「上游」，范围也超过本次验证。本次只做一个更小的派生候选：每只球第一次出现有效液体喷流时，按当时`V_total / (10s * Q_physical)`算出一个倍率并冻结到本次排水结束；同一个倍率既乘喷口流量，也乘整个`transferLiquid`算出的`dv`，之后仍执行原有25%上游库存上限和下游容量上限。产品Core未修改。

候选源码快照为[`candidate/liquid-time-scale-candidate.swift`](candidate/liquid-time-scale-candidate.swift)，可读片段为[`candidate/A2LiquidTimeScaleCandidate.swiftfrag`](candidate/A2LiquidTimeScaleCandidate.swiftfrag)，精确插入脚本为[`candidate/insert_time_scale.py`](candidate/insert_time_scale.py)。复现：

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/liquid_main.swift -o data/investigations/liquid-drain-duration/candidate/liquid-time-scale-candidate.swift
python3 data/investigations/liquid-drain-duration/candidate/insert_time_scale.py data/investigations/liquid-drain-duration/candidate/liquid-time-scale-candidate.swift
swiftc -O data/investigations/liquid-drain-duration/candidate/liquid-time-scale-candidate.swift -o /private/tmp/balloon-a2-probe/liquid-time-scale-candidate
/private/tmp/balloon-a2-probe/liquid-time-scale-candidate --drain --seconds 20
/private/tmp/balloon-a2-probe/liquid-time-scale-candidate --drain donut --seconds 80
```

| 形状 | 首次有效出水倍率 | 半排s | 排空s | 是否在8到14s |
|---|---:|---:|---:|---|
| round | 8.258603 | 7.50 | 14.10 | 否，超0.10s |
| heart | 9.132598 | 7.50 | 13.50 | 是 |
| bunny | 4.105979 | 6.50 | 12.80 | 是 |
| donut | 3.262709 | 3.00 | 24.50 | 否，过慢 |
| rabbit-cookie | 10.060164 | 5.50 | 10.70 | 是 |
| notes | 8.962756 | 6.10 | 12.10 | 是 |
| treble | 6.811121 | 4.60 | 8.80 | 是 |

候选由倍率10的4/7改善到5/7，但仍没有通过七形状目标。round以0.1s采样口径首次低于2%在14.1s，严格按8到14s判失败；不把采样边界改写成通过。donut在20s仍剩6.29%，24.5s才低于2%，因此按约束停止，不调整统一目标时间或倍率。

donut的结果说明「给所有现有液体流量统一乘时间倍率」仍不足。该倍率只能放大已经由现有模型算出的流量；`transferLiquid`在乘倍率之前仍会按link方向、喉道堰高和液面水头过滤，`head <= 0`直接不流（`GasNetwork.swift:785-810`）。本次没有逐link诊断，不能仅凭总量表断言具体是哪一条link或哪一道限制主导。下一步若继续，应记录每条link的液量、`head`、`sill`、未缩放流量及两道限幅命中，而不是再扫统一倍率。

原始输出：[`raw/candidate-time-scale-20s.txt`](raw/candidate-time-scale-20s.txt)和[`raw/candidate-time-scale-donut-80s.txt`](raw/candidate-time-scale-donut-80s.txt)。这些数字属于一次性scratch候选，不是产品默认行为。

## Donut逐link定位

在同一候选上只跑donut，按总水量分成100%到50%、50%到6%、6%到2%三段累计。每个link与流向记录两端液量、有效水头、堰高、通道截面、未缩放流量、乘倍率后的请求流量、实际移动流量及库存/容量限幅命中。没有逐子步打印。派生源码为[`candidate/liquid-time-scale-donut-trace.swift`](candidate/liquid-time-scale-donut-trace.swift)，插入脚本为[`candidate/insert_donut_link_trace.py`](candidate/insert_donut_link_trace.py)，原始结果为[`raw/candidate-donut-link-trace.txt`](raw/candidate-donut-link-trace.txt)。复现命令：

```bash
cp data/investigations/liquid-drain-duration/candidate/liquid-time-scale-candidate.swift data/investigations/liquid-drain-duration/candidate/liquid-time-scale-donut-trace.swift
python3 data/investigations/liquid-drain-duration/candidate/insert_donut_link_trace.py data/investigations/liquid-drain-duration/candidate/liquid-time-scale-donut-trace.swift
swiftc -O data/investigations/liquid-drain-duration/candidate/liquid-time-scale-donut-trace.swift -o /private/tmp/balloon-a2-probe/liquid-time-scale-donut-trace
/private/tmp/balloon-a2-probe/liquid-time-scale-donut-trace --drain donut --seconds 30
```

资产映射另由`--dump donut --seconds 1`确认：气嘴腔为0，六条link依次为0-1、0-5、1-2、2-3、3-4、4-5，全部没有throat。该命令使用`boundary=true`的另一种世界，只采用开头的静态区域与link映射，不把后续流量数字混入本表；完整输出留在[`raw/donut-structure-boundary-world-not-comparable.txt`](raw/donut-structure-boundary-world-not-comparable.txt)。

阶段末水量已经定位残水：

| 阶段末 | 总水量约mL | chamber0 | chamber1 | chamber2 | chamber3 | chamber4 | chamber5 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 50% | 2965.5 | 0.00 | 0.37 | 0.01 | 0.08 | 2.25 | 2962.81 |
| 6% | 356.0 | 1.70 | 0.04 | 0.01 | 0.01 | 2.77 | 351.45 |
| 2% | 118.7 | 0.00 | 0.08 | 0.03 | 0.01 | 0.69 | 117.84 |

从半排开始，几乎全部余水都停在chamber5。它有一条直接路径link1流向气嘴腔0；该主路径的阶段量如下：

| link1流向5→0 | 上游平均水量mL | 有效水头mm | 通道截面mm² | 未缩放流量mL/s | 乘倍率后请求mL/s | 实际移动mL/s | 库存限幅 | 容量限幅 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 前50% | 2857.18 | 151.06 | 1064.57 | 418.52 | 1365.49 | 803.91 | 0/591 | 34/591 |
| 中间44% | 1537.84 | 146.50 | 43.26 | 45.58 | 148.71 | 148.71 | 0/4168 | 0/4168 |
| 末6% | 229.16 | 102.31 | 20.23 | 17.30 | 56.45 | 56.45 | 0/993 | 0/993 |

结论明确：

- **不是压头接近0**：主路径末6%平均有效水头仍为102.31mm，只比前50%的151.06mm低32%；未缩放流量却降了95.9%。
- **不是几何堰**：donut六条link均为直接相邻、没有throat，逐link`sill`均不存在；主路径没有`sillBlocked`。
- **不是库存或容量限幅**：主路径末6%的两种限幅均0次命中，请求流量56.45mL/s与实际移动流量完全相同。早期34次容量限幅没有延续到慢段。
- **慢因是通道截面随空腔塌缩**：主路径截面由前50%的1064.57mm²降到末6%的20.23mm²，只剩1.9%。当前直接相邻link用两腔中当前面积较小者的`2A/P`和两腔当前深度计算通道（`GasNetwork.swift:800-805`）；气嘴腔0被先抽空并塌缩后，它反过来把chamber5到出口的输水截面压到接近0。t_half为3.0s，而后半程还需21.5s，与这一下降一致。

这组证据指向真实液体通路实现，而不是继续选择产品时长倍率。下一步应先把「直接相邻腔的水力通道」改为代表真实共享边界或稳定孔径的几何量，再复跑同一个`tau=10s`候选；不应继续扫描倍率。本轮只完成定位，没有修改Core或提出逐link归一化实现。

## 环境

- 源码：HEAD`ea4ebf7c237774ab3869792ea38e67ba42878ba2`，本轮未修改`Sources/BalloonCore/`
- 机器：MacBook Air，Apple M5，10核，16GB
- 系统：macOS26.5.1（25F80）
- 编译：Swift6.3.3，`swiftc -O`，arm64-apple-macosx26.0
- scratch：`/private/tmp/balloon-a2-probe`
