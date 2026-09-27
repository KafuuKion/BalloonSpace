# Q82单帧局部充盈气体功诊断

## 范围与口径

这是诊断，不改变决策277公式或产品默认。测试用notes fixture、无重力、1/240秒单帧ledger：先提交一帧充气，再从该提交状态提交一帧放气。对每帧，在接受位置x1处计算精确材料势能差`E(n1,fixed(n1),x1)-E(n0,fixed(n0),x1)`。`fixed(n)`保持起始区域偏移`f-Phi(n0)`，并按`localFillInputWork`相同方式限幅。近似误差定义为精确差值减`gasInputWork`。账本残差为`deltaK+deltaStored+ledgerDissipation-ledgerInput`；以该误差修正gas输入后剩余残差等于`residual-approximationError`，据此报告有符号修正占残差比例。

## 结果

| 帧 | 精确固定位置差(J) | gasInputWork(J) | 精确差值减近似(J) | 账本残差(J) | 有符号修正占残差 | 修正后残差(J) |
|---|---:|---:|---:|---:|---:|---:|
| 充气 | -3.353301667721861e-08 | 5.2545261257454015e-08 | -8.607827793467262e-08 | -3.029505307725122e-04 | 0.0284% | -3.028644524945775e-04 |
| 放气 | -6.222691937364735e-08 | 2.3974446119955512e-08 | -8.620136549360286e-08 | -2.722493818133832e-07 | 31.66% | -1.8604801631978033e-07 |

此单帧充气中，端点导数近似误差相对残差很小，不能解释该帧的主要账本残差。放气对照中，误差方向与残差相同，按该修正可解释约31.66%，仍留下约1.86e-07J残差。结果只覆盖这两个单帧样本，不外推为一般结论。

## 门结果与原始记录

`swift test --disable-sandbox --filter WorldLocalFillGasWorkDiagnosticTests/testOneFrameChargeAndDischargeGasWorkAgainstExactFixedPositionPotential`通过，1项测试、0失败。完整构建与测试输出及两帧原始读数见[q82-gas-work-diagnostic-xctest.log](q82-gas-work-diagnostic-xctest.log)。
