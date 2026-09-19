# Donut直连液体通道的当前共享界面诊断

## 目的

本轮只回答一个问题：donut排水末段的直接link`5→0`是否因为真实共享界面已经夹窄，还是现有整腔`2A/P`口径额外低估了仍开放的界面。没有修改产品Core，没有扫描倍率，也没有实施固定标准态截面。

诊断沿用此前一次排水过程时间倍率候选：首次有效出水时按`V_total/(10s×Q_physical)`冻结倍率，并把同一倍率用于喷口和腔间液体流量。只运行donut一次。原有阶段流量字段之外，派生探针逐阶段聚合以下量：共享两顶点的当前弦长和标准弦长、上游与下游腔的当前和标准`depth()`、当前和标准`meanDepth()`、旧公式的`2A/P`宽度，以及按当前共享弦和当前较小`meanDepth()`计算的对照截面。

## 复现

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/liquid_main.swift -o data/investigations/liquid-direct-link-geometry/candidate/liquid-direct-link-geometry.swift
python3 data/investigations/liquid-direct-link-geometry/candidate/insert_time_scale.py data/investigations/liquid-direct-link-geometry/candidate/liquid-direct-link-geometry.swift
python3 data/investigations/liquid-direct-link-geometry/candidate/insert_donut_link_trace.py data/investigations/liquid-direct-link-geometry/candidate/liquid-direct-link-geometry.swift
python3 data/investigations/liquid-direct-link-geometry/candidate/insert_shared_interface_trace.py data/investigations/liquid-direct-link-geometry/candidate/liquid-direct-link-geometry.swift
swiftc -O data/investigations/liquid-direct-link-geometry/candidate/liquid-direct-link-geometry.swift -o /private/tmp/balloon-a1-build/liquid-direct-link-geometry
/private/tmp/balloon-a1-build/liquid-direct-link-geometry --drain donut --seconds 30 > data/investigations/liquid-direct-link-geometry/raw/donut-shared-interface-trace.txt
```

原始输出为[`raw/donut-shared-interface-trace.txt`](raw/donut-shared-interface-trace.txt)。插入脚本与当次派生Swift源码在`candidate/`。运行结果与上一轮候选一致：倍率`3.262709`，半排`3.00s`，首次低于2%为`24.50s`。

## link5→0结果

| 阶段 | 当前共享弦mm | 标准共享弦mm | 上游当前/标准depth mm | 下游当前/标准depth mm | 上游/下游当前meanDepth mm | 旧`2A/P`宽度mm | 当前共享界面对照截面mm² | 旧截面mm² |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 前50% | 131.429 | 114.816 | 257.750/175.514 | 43.857/153.315 | 124.171/17.779 | 27.305 | 1435.613 | 1064.571 |
| 中间44% | 107.178 | 114.816 | 183.312/175.514 | 15.332/153.315 | 87.039/4.606 | 14.401 | 401.023 | 43.261 |
| 末6% | 74.150 | 114.816 | 74.581/175.514 | 15.332/153.315 | 32.981/1.463 | 21.244 | 85.788 | 20.227 |

末6%不能表述为「真实界面完全没变」：共享弦保留标准态的64.6%，上游`depth()`保留42.5%，已经排空的下游腔`depth()`降到标准态的10.0%。真实界面确实被压薄，但没有闭合。

现有公式还叠加了另一层低估：末6%的`2A/P`宽度只有当前共享弦的28.7%，即当前共享弦是该估计的3.49倍。保持现有较小`meanDepth()`不变，只把宽度换成当前共享弦，对照截面就是`85.788mm²`，为旧`20.227mm²`的4.24倍。这说明慢段既包含下游空腔变薄这一真实形变，也包含把整腔水力宽度误当作共享界面宽度的模型误差。

因此不采用固定`rest`截面。固定截面会在用户真正把共享界面夹窄时仍按标准开口输水，违背液体应随形变合理流动的正向要求。

## 后续模型与行为红测

直接link应使用当前共享界面几何：宽度取共享两顶点的当前距离，深度取两侧当前有效深度的较小值，继续用椭圆截面。这样自然状态不会因另一腔整段面积缩小而额外关闭；用户把共享弦或腔厚夹窄时，截面和流量会同步降低。喉道link仍使用真实喉道区域，不在此项修改。

红绿测试应量实际转移行为，不断言公式返回值：

1. 「开放分区能排水」：用真实donut资产和`PhysicsWorld`走现有换水、解开气嘴、腔间转移入口。自然末段共享弦仍开放时，chamber5的水应继续明显转入气嘴腔，完整排水应进入8到14秒目标。当前候选24.50秒，先红。
2. 「夹窄会减流」：在相同液量和水头下比较自然界面与真实压窄共享界面的固定时窗转移量，断言压窄后的转移量更少，接近闭合时趋近零。测试读取`GasNetwork.update`后的实际液量变化，不读取截面helper。该项防止为缩短排水时间而把通道错误固定为标准态。

实现候选还需同时观察水的重量、液面和形变是否合理，以及软体是否保持柔软、有弹性和3D厚度观感；本轮没有实现或运行这些后续验收。

本次在隔离worktree`/private/tmp/balloonspace-liquid-integration`、基线`a11593e17c500ef4c5fbce4fbf7f8b05e2944ca0`上运行；A1仅改变抓取力默认值，不进入本探针的液体路径。机器为MacBook Air（Apple M5、16GB），macOS26.5.1，Swift6.3.3。产品`Sources/BalloonCore/GasNetwork.swift`与旧调查`data/investigations/liquid-drain-duration/`均未修改。
