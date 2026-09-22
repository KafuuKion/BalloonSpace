# notes接触距离精度动态A/B

日期：2026-09-22

任务标识：`notes-contact-distance-precision-2026-09-22`

状态：12帧前门完成，384帧手势在frame42首次`stalled`并停止。未运行径向与充气首3帧回归。旧阶段结果保留在`notes-contact-separated-solve/`，本目录没有覆盖。

Kernel来源提交为`3ba1986ef423fdbcf88bbf08871168a003e6c067`，本probe分支cherry-pick后的真实提交为`4f51bd51bcb26eb1307fb2f4dc44148485e46cc2`。只改变内投影点到边距离和有向垂直法向的Double表示；接触能量、二阶近似、CCD、材料、参数、2substeps和8outer预算不变。

协议沿用真实notes normal/fill0.5，固定节点84和83，抓取节点41，方向`[-0.9533999322530075,0.3017094118186584]`，以1m/s移动200mm（24帧），保持240帧，松手120帧。材料为`compressionResistant`，面积为`sharedCavity`，接触为`areaWeightedBarrier`，`dt=1/120s`。

## 12帧前门

运行时间：2026-09-22T17:28:27+0800。

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-contact-distance-precision.sh prefix
```

前门完成到frame12，0严格交叉、0材料反向，最小材料Jacobian0.877783，最小gap4.134854e-12m，峰值抓力2258.339526N，峰值跟随误差45.166791mm，Kernel累计墙钟0.184291s。

## 384帧首失败

运行时间：2026-09-22T17:29:21+0800。

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-contact-distance-precision.sh full
```

运行在hold阶段frame42首次`stalled`，没有进入release。失败前及失败帧均为0严格交叉、0主体严格交叉、0材料反向；轨迹最小材料Jacobian0.877697，最小gap5.160430e-14m，峰值抓力7257.376019N，峰值跟随误差145.147520mm，峰值去刚体边界形变17.698462mm，累计Kernel墙钟0.782108s。

frame41用满16个outer并返回`completed`，16次均为可行性限步，接受比例从7.573216e-8降至7.397442e-8。frame42在substep0的前3个outer接受约7.38e-8至7.36e-8，第4个outer接受比例为0，`minimumFeasibilityStepScale=0`并以`stalled`停止；最后相对线性残差为1.354648e-4，输入与方向均未据此宣称非有限。该结果表示精度修正没有让完整notes手势通过，也不能由0交叉写成行为通过。

`full-failure-replay.json`保存frame42步入口的178组positions、previousPositions、velocities、inverse masses，以及grab目标、frame、fill、dt、substeps、材料模式和末次可读substep/outer。`full-results.json`同时保存上一接受帧与失败返回帧坐标和逐outer数据。下一步若继续，应只诊断该首次stall，不调整材料、抓取或预算。

![接触距离精度版本首失败轨迹](failure-trajectory.svg)
