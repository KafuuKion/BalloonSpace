# `stalled`停止诊断

正式轨迹使用提交`d09754f`进入本分支的Kernel，不含诊断字段。以下先保留正式轨迹的四个停止点，再给scratch副本的只读instrumentation结果。scratch只新增读数，没有改阈值、材料、质量、目标或迭代预算，但新增浮点运算改变了近舍入阈值的代码生成路径，因此不能把scratch内部量反套给未逐值复现的正式停止点。

## 正式轨迹停止点

`stalled`在代码中表示稀疏Cholesky已返回方向，但从材料正向上限开始逐次减半后，没有找到使总Phi严格下降的可接受位置；它与`factorizationFailed`分开。这里只能确认严格下降条件未满足，不能据此直接断言物理失稳或材料屏障卡住。

|形状与场景|帧及阶段|Phi前/后|接受比例|相对线性残差|边界速度m/s|末帧边界形变m|相对当前X最小detF|面积残差m²|
|---|---|---:|---:|---:|---:|---:|---:|---:|
|round充放气|63，fill=0.5，停止充气后第3帧normal持有|8.92877e-12/8.92877e-12|0|2.48e-15|1.44e-5|4.13e-8|1.000000|1.50e-10|
|round双锚拖拽松手|143，fill=0.5，松手后第98帧|1.13872e-9/1.13872e-9|0|1.73e-14|7.34e-4|1.73e-6|0.999955|3.36e-9|
|treble static-max|41，fill=1，固定max目标静置|0.825483/0.825483|0|2.69e-14|4.21e-7|0.019936|0.757581|-0.00148516|
|treble充放气|73，fill=0.5，停止充气后第13帧normal持有|4.10890e-15/4.10890e-15|0|2.24e-16|3.32e-5|7.13e-9|1.000000|-3.72e-11|

代码确认：四条末outer的线性绝对残差分别为5.96e-26、5.82e-24、8.31e-20和4.97e-28，均不是分解失败；`phiAfter=phiBefore`且接受比例为0。实测：两条充放气停止点都已接近normal参考和面积目标，且不在targetState切换帧；round拖拽停止点处于松手衰减段；treble static-max处于固定max目标，速度很低但仍有19.936mm边界形变和0.00148516m²面积欠量。有限柔度面积模型允许非零面积残差，此数值不单独构成物理失败。

## scratch只读instrumentation

保留的`instrumentation.patch`新增每个outer的梯度、提议位移、预测下降、舍入门、初始几何可行比例和回退过程读数。`results.json`和`run.log`是实际输出。

复跑命令如下。它只在scratch复制Kernel并应用留档patch，不修改正式Kernel：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/expanded/stall-diagnostic/run.sh
```

|形状与场景|采样帧及结果|substep/outer|Phi前/后|gradient norm|delta norm|max particle delta m|predicted decrease|64eps Phi|比值|初始feasibility|回退次数/末比例|最小trial Phi差|
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|round双锚拖拽|f143，`converged`，未复现正式`stalled`|1/4|1.1387168357629164e-9/同值|1.43774e-12|4.05915e-15|6.67788e-16|4.11930e-28|1.61821e-23|2.55e-5|未执行|0/未执行|未执行|
|round充放气|f63，`converged`，未复现正式`stalled`|1/2|8.928766332079115e-12/同值|1.60109e-12|3.55475e-16|4.87034e-17|4.10441e-28|1.26885e-25|0.00323|未执行|0/未执行|未执行|
|treble static-max|f41，`converged`，未复现正式`stalled`|1/5|0.8254833354744066/同值|1.48801e-6|1.22917e-8|6.81138e-9|6.73682e-15|1.17308e-14|0.574|未执行|0/未执行|未执行|
|treble充放气|f63，`stalled`，比正式f73提前|1/7|1.825634673139017e-7/同值|1.87391e-9|2.96781e-11|5.36850e-12|6.37806e-21|2.59438e-21|2.458|1|53/2.220446e-16|0|

四条scratch帧的`feasibilityLimitedUpdateCount=0`且`minimumFeasibilityStepScale=1`。代码确认：前三条由`predictedDecrease<=64*eps*Phi`在line search前返回，所以初始feasibility与trial Phi差没有被计算，JSON按未量省略。第四条进入line search，初始feasibility为1，逐次回退53次至2.220446e-16，最小trial Phi差仍为0。它是实测的舍入精度内无法证明严格下降，不是几何可行步限制。

推断：正式四条termination对近舍入阈值的浮点代码路径敏感。scratch没有逐值复现正式四点，尤其无法越过treble充放气f63取得原f73内部量，因此本证据只能证明存在数值终止反例，不能为正式停止点补写未实测的内部原因。treble static-max正式轨迹的Phi与形变仍大，形态继续保留为产品评审项。
