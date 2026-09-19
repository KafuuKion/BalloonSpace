# 当前共享界面的液体输送

## 改前复现

来源：main的3c2d13b，接续已完成的liquid-direct-link-geometry调查。仅处理无喉道的直接相邻腔，不改变喉道、喷口时间倍率、膜求解或资产。

新增LiquidInterfaceTests使用真实donut资产的5→0共享边。保留真实多边形与体积映射，只把两个共享端点按1、0.1、0倍压向中点；各场景向chamber5加入当前腔体积70%的水，在固定几何下调用GasNetwork.update一个1/240s子步，读取chamber0实际获得的水量，检查总水量守恒。

| 场景 | 改前转移量mL |
|---|---:|
| 自然开放 | 29.279874 |
| 宽度剩10% | 19.196841 |
| 完全闭合 | 18.337788 |

`before-red.log`为实际行为红测：1项1失败，闭合界面仍输水。`initial-compile-error.log`是测试最初误用positions的私有setter，改用已有setVertex后才跑出上述红测，不把编译错误计为红。

命令：`swift test --disable-sandbox --scratch-path /private/tmp/balloon-a4-settings --filter LiquidInterfaceTests`。机器MacBook Air M5、16GB、macOS26.5.1、Swift6.3.3、SwiftPM debug。比较判断不钉旧流量，只要求开放能输水、夹窄减流、闭合停止且总量守恒。失败后应修通道几何，不能通过固定标准态截面或放宽零流量判据消除失败。

## 候选实现与绿测

候选在GasNetwork构造时缓存直接相邻腔共享边的顶点索引，子步中使用当前共享边长，保留现有两侧meanDepth、压头、库存与容量限制。没有新产品旗子。补丁与待接入测试存于candidate/，当前main产品源码已恢复3c2d13b的原文；没有把局部通过但整体未验收的候选留作默认。

| 场景 | 候选转移量mL |
|---|---:|
| 自然开放 | 28.500159 |
| 宽度剩10% | 2.748140 |
| 完全闭合 | 0 |

同项实际绿测1项0失败。随后test_fast只跑LiquidInterfaceTests、LiquidOutflowTests、GasNetworkTests、WaterGrabTests，共22项通过，覆盖七形状水/气抓取，脚本墙钟84s含编译，SwiftPM debug。改Core期间按规定跑A到E，68项通过；去耗时字段后两口径md5分别为5f3d81379cfd2a76207b7d702f27de96与bdcf5a12deee0385682f45ed7305dacd。报告与JSON存本目录；`data/tests/swift-reference-run-2026-09-19-local.json`与本目录既有`reference-run.json`已确认字节相同，新增文件已归档为`reference-run-local.json`，不覆盖既有tracked留档。

## 全过程结果改变了下一步

将同一「首次出流归一化到10s」scratch候选与新界面宽度组合，只跑受影响的donut。原候选24.5s低于2%，当前候选30s仍剩20.35%（1205.27mL），不能认定A2已修。`donut-time-candidate.txt`为首轮，`donut-time-trace.txt`是为解释反向结果补录的逐秒状态。

30s时，水主要在chamber4和5（366.41与837.59mL），气嘴腔0仅0.22mL；气嘴腔meanDepth为0.39mm，chamber5为68.77mm。喷口报告的可用流量346.99mL/s，而29到30s真实总水量只减少54.36mL。它表明出口受供水限制，换成当前共享宽度仍未消除空腔极薄与液体分布的耦合。此处不能仅由截面公式断言新模型整体更正确，也不能再用放大倍率掩盖。

额外把同一派生探针的时间倍率固定1，确认产品原时间尺度下的行为：donut首次低于2%为51.6s，110s剩2.42mL，见donut-product-trace.txt。终端还记录9次不可恢复形状复位。历史默认78.4s并非本轮同步对照，不能把51.6s写成已证明的产品改进，更不能以复位后的成功排空替代稳定性验收。该运行只用于确定候选不能直接推广；本轮未追加倍率扫描。

诊断复现（不执行）：先复制当前源码到隔离scratch，在源码副本中应用`candidate/shared-interface.patch`，再用现有`amalgamate`生成`liquid_main`派生文件；随后把相邻`liquid-drain-duration/candidate/insert_time_scale.py`和本目录`insert_drain_trace.py`按该顺序插入派生脚本，最后用`swiftc -O`编译。不得在已生成的amalgam上反向应用Core补丁。命令分别为`--drain donut --seconds 30`与`--drain donut --seconds 110 --physical-time`。后一个参数只在派生诊断中把统一倍率置1，不进入产品代码。机器同上。

## 决定与接续

局部闭合漏水是已证实缺陷，但这一候选不是完整A2修复。暂不合入，pending测试不放进默认Tests，以免让既有套件长期红。接续先核对C8的液体体积、空腔厚度与膜形态耦合，以及单向出流和喷口实际浸没条件，再决定液体时间尺度；必须保留闭合停流、夹窄减流的行为回归。此顺序避免在局部公式上继续parameter hunting。真实水球形态和渲染联测尚未完成。
