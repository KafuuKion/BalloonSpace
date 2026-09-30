# 原生进程并行组装ABBA测量

本目录记录BalloonSpace2.1.0(build4，修订8730537)在四个气球场景中的一次原生ABBA测量。运行顺序为关闭、开启、开启、关闭，每臂安排12秒测量；四个进程均由本次runner启动并在结束时退出。本文中的呈现回调和物理发布率是诊断计数，不是光学FPS，也不表示CPU占用。

## 输入、运行和恢复核对

分析脚本读取`events.ndjson`及本目录的输入副本，不连接App，不发送IPC。事件记录包含唯一的`experiment.finished`且`success=true`；四臂各有12个measurement样本和至少两个startup样本，启动PID互不相同，四个`arm.exit`均为returncode0。运行元数据记录版本2.1.0、build4、rev8730537及应用可执行文件SHA256`ce0d21...ee10`。运行使用ABBA顺序，四臂均请求VECLIB_MAXIMUM_THREADS=1和BALLOON_FRAME_CADENCE_DIAGNOSTICS=1，模式变量依序为0、1、1、0。

输入守卫为world文件2240字节、SHA256`796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51`，settings文件9742字节、SHA256`ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1`。脚本逐字节核对`original.bytes`、`paired-input.bytes`和`original-manifest.json`，并核验事件中两项`original.restored`的哈希。每臂进程退出后都有world/settings记录，settings哈希与原始守卫相同。ABBA模式每臂的ping和metrics都与请求的组装模式一致，ping还报告已发布权威、岛上限4、无失败；每次metrics快照内`latestWork.tick`等于`physics.lastTick`。每个样本的气球列表均为相同的四个对象，未暂停且rejectedAttemptTotal为0。各IPC按顺序读取，ping、metrics、list和retreat不构成同一时刻的原子快照。

## 结果

以下是四臂各自12个measurement样本的描述性结果。sim/wall取首末retreat报告模拟时间差除以首末measurement样本完成墙钟差；它不是严格同步的整臂计时。workTotals差值从该臂最后一个startup-ready metrics快照累计到最后一个measurement metrics快照。

| 臂 | 模式 | sim/wall | normal surface呈现率均值，中位数 | 物理发布率均值，中位数 | physics step均值，中位数 | workTotals增量：帧、segment、求解 |
|---|---|---:|---:|---:|---:|---:|
| 1 | 关闭 | 0.49830 | 31.58，33.00 | 31.92，32.00 | 36.85ms，42.11ms | 387，1548，4615 |
| 2 | 开启 | 0.49963 | 31.33，29.50 | 31.50，28.50 | 33.37ms，37.02ms | 383，1532，4341 |
| 3 | 开启 | 0.49817 | 31.08，29.50 | 31.25，29.50 | 33.88ms，33.30ms | 382，1527，4339 |
| 4 | 关闭 | 0.49373 | 31.17，28.50 | 31.25，28.50 | 35.87ms，33.07ms | 378，1512，4289 |

每臂的normal surface呈现率、物理发布率、step均值/中位数/最小值/最大值和workTotals完整差值在`analysis.json`中；每个测量样本的字段及跨metrics快照累计差在`measurement-samples.tsv`中。开启臂的sim/wall约0.498至0.500，关闭臂约0.494至0.498。四个短测臂中presented rate均值约31次/秒；这不能证明它是屏幕光学帧率，也不能代替实际拖动手感验收。

## full标签样本

`powerLevel`只说明对应metrics样本上的标签，不代表此前完整一秒都处于该电源状态。第一臂有11个full标签样本及1个idle样本，full子集为连续样本1至11；第二、三臂均12个full样本；第四臂有11个full样本及1个idle样本，full子集为样本1至10及12，标签中间有缺口。对各自full标签样本仍报告呈现率、物理发布率和step统计，但不计算full-only sim/wall。第四臂存在标签缺口，不能把隔着idle样本的模拟时间与墙钟时间当作纯full区间。

## 可复算文件

运行`python3 analyze_native_abba.py`会重新读取原始事件及输入副本，核对预期包版本/构建/修订、实验成功标记、每臂请求模式、PID和退出状态、输入和恢复SHA、指标/快照标签一致性、样本数及计数器单调性，然后重写派生的`analysis.json`和`measurement-samples.tsv`。该命令仅离线解析本地数据，不启动App或发送IPC。`analysis.json`记录原始事件文件SHA256`ec3bb63fc8c2519d4cc236e7e9be024e3cff81cd0bccc831a207122062a00e90`。

## 解释边界

ABBA只能描述这次构建、四球场景和短测窗口中的观察值。四臂不是统计显著性检验，也不能单独证明并行组装带来因果收益、长期稳态性能或真实窗口拖动体验。计数、step时间和sim/wall分别来自不同诊断与顺序IPC，不能合并成原子帧。`maximumFinalAwakeIslandCount`是记录区间中的高水位语义，不是每段瞬时并行worker占用；workTotals差值也不是CPU时间。
