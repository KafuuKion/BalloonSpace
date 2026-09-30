# 局部曲率折入审查

审查范围：只读生产Kernel及PortableSparseCholesky和5个新增测试方法，未修改生产、未编译或运行backend。

## 已确认实现正确的部分

普通正曲率行只有全部下三角CSC槽已存在且DOF唯一时整行折入，缺任何槽保留完整Schur行，等式始终保留。CSC查找使用min/max规范无序DOF，未改变columnStarts和rowIndices。折入只改变同一H的分解，完整gradient不变。completeSchurSolve用原完整system计算残差，包含全部折入和未折入曲率；remainingIndices把等式乘子映射回原索引。原生与portable稀疏RHS均以+=累加重复DOF，保持相同Jacobian。因子化失败时最多重做一次原Schur表达，没有增加时间细分、Newton迭代或修改模型。

## 因子化成功不等于保存了原算子

最初消息用J²*C算序描述J=[1,0.2]、C1e20的正pivot，这是错误算序，已立即纠正。生产使用C*J_i*J_j。按生产算序，J=[1,0.2]、C1e20的标量第二pivot为0，会走已有因子化失败回退。不能把此用例报为「成功因子化但失准」的实测。

J=[1,0.7]、C1e20才是同生产算序的正pivot反例：显式下三角[1e20,6.999999999999999e19,4.899999999999999e19]，标量第二pivot8192>0，得到方向[-0.0001273193359375,0.000181884765625]，而原行算子的正确方向是[-0.7,1]。这是未编译的标量Double算式负控，不是portable或Accelerate的实际运行结果。backend因重排或内部算式不同，是否具体返回成功需由新增测试验证。

第一版算术eligibility使用candidateDiagonal.ulp<abs(unfoldedDiagonal)，能阻止C1e20，但只防原底座完全抹掉。J=[1,0.7]、g=[0.7,-1]、B=I、C1e12仍可通过该guard，标量正pivot1.489868164，方向[-0.70006194182689,1.000088488324129]，切向误差8.85e-5；C1e15仍允许折入，方向第二分量0.9536，误差4.64%。原行算子对这组垂直梯度的解始终为-g。对应原始数值、算序、eligibility和方向在`local-curvature-arithmetic-review.py`与json中留档，所有行标明尚未编译backend。

## 必要修正与范围

root认可将折入eligibility加强为candidateDiagonal.ulp<=sqrt(Double.ulpOfOne)*abs(unfoldedDiagonal)，在写入整行前检查，任一不满足则保留原Schur表达。预算来自浮点精度，要求基础数值尺度保留约7位有效数字，与已约定C1e8压力用例精度一致。这只选择同一H的数值表达，不限制接触刚度，不改力、能量、Hessian、物理门槛、迭代或线搜索。

guard不依赖residualCheck，关闭诊断时仍必须执行。测试需同时覆盖true/false、两backend、结构缺槽与结构完整两种模式，并在同一方法中增加C1e12/C1e15及J=[1,0.7]的垂直梯度。原初guard源码和测试只读快照存放`local-curvature-initial-guard-source/`，manifest保存SHA256，不能将这份快照误认最终加强guard的回归结果。

该对角预算是保守的表示选择检查，不构成任意病态原B的全局条件数证明。当前审查未新增框架，也未宣称原生接触卡顿已经解决。后续需要最终guard回归和真实资产同输入独占对照，才能报告性能与残差结果。
