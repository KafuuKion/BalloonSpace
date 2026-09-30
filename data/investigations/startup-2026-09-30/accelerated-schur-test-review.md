# Schur稠密求解替换的独立验证

日期：2026-09-30。生产源码保持不动，主agent独占Kernel.swift。新增文件为Tests/BalloonWorld2Tests/AcceleratedSchurSolveTests.swift。本次未编译、未运行测试、未执行原生UI操作，耗时估计不是实测。

## 已确认的成本结构

Kernel.solveSparsePositiveDefinite先分解K0，一次或批量求解baseGradient及m条低秩Jacobian。completeSchurSolve构造m×m矩阵J*K0^-1*Jᵀ并按对角缩放，普通曲率行添加1/secondDerivative，等式行不添加该项。原私有solveDensePositiveDefinite采用Swift稠密Cholesky，分解复杂度O(m³)，稠密存储O(m²)，Schur组装涉及m²次Jacobian投影。以主agent原生测量的m=331计，分解约需331³/3，即约1200万浮点运算；没有据此推断全部帧耗时来自分解，组装、稀疏多右端求解和外层反复迭代仍会耗时。

将同一缩放矩阵交给Accelerate稠密Cholesky保持相同方程、曲率、梯度和等式约束，不减少m，也不改变复杂度阶数。该替换保持失败合同需要保留：读取原有下三角、非正/非有限普通曲率拒绝、非正/非有限Schur对角拒绝、分解/代入失败拒绝、非有限解拒绝，包括residualCheck=false。浮点求和次序可能变化，近奇异正定矩阵的接受与拒绝边界不能仅凭代数等价宣称完全一致。

摩擦预测有额外合同：生产解由baseGradient与低秩firstDerivative构成；预测会改变baseGradient但不回写完整system.gradient。不能将所有调用的右端改为-system.gradient。residualCheck=false只关闭诊断计算，不授权接受非有限解。

## 新增7项测试

1. 24自由度、331条确定性重叠曲率行，同时包含K0稀疏行及xy拖曳耦合。独立组装完整H，带主元消去解H*x=-gradient，检查参考解及完整残差。
2. 同样331行，正曲率从1e-6到1e6跨12个数量级。重复支持使Schur尺寸远大于原始系统，完整H条件由独立逆矩阵范数验证，不能通过放宽病态fixture的容差掩盖错误。
3. 331条普通行加2条独立等式，完整26阶KKT参考求解，同时验证生产自己的等式/平衡残差。
4. 两条近相关但独立等式，第二条多0.01分量。约束唯一确定x=(-0.2,-0.1)，额外1e-10精度门，区别于严格重复等式。
5. 严格重复等式使Schur奇异，应拒绝；负K0对角应拒绝。
6. 曲率为0、负数、Infinity、NaN，以及firstDerivative/equalityResidual为非有限值，应拒绝，后两者明确覆盖residualCheck=false。
7. 预测baseGradient改变而完整gradient未改变时，仍按预测右端求解；关闭残差诊断保持NaN诊断字段。

两个K0后端均通过生产入口验证。完整矩阵参考不使用生产稀疏分解、Schur约化、Cholesky或LAPACK。舍入预算预先定义为64*Double.ulpOfOne*(m+n)^2，解差限乘以独立测得的完整矩阵无穷范数条件估计，同时限制fixture条件上限，完整方程的归一化残差另设舍入预算门。该预算是测试的浮点误差口径，不修改生产停止门。

最大参考矩阵26阶，独立条件估计需要26次小矩阵消去。只有3项被测Schur达到331/333阶。预期全套在1秒级，具体耗时和通过状态由主agent统一Release测试确认。未将测试预计成本作为原生性能验收。
