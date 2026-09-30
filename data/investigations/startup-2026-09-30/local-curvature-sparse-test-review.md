# 局部正曲率折入现有稀疏槽位的验证

日期：2026-09-30。本次仅新增Tests/BalloonWorld2Tests/LocalCurvatureSparseSolveTests.swift，没有修改生产源码，没有编译或运行测试。主agent负责Kernel实现及统一构建。

新增5项确定性短测试，两种K0后端各运行。测试调用Kernel.solveSparsePositiveDefinite，每次均比较columnStarts和rowIndices前后完全一致。完整H和KKT参考通过原始Jacobian所有有序项对独立组装，不读取稀疏槽位，不镜像整行折入判断；参考解采用带主元消去。

1. 4自由度，现有K0覆盖完整{0,1,2}块。未排序普通Jacobian=[(2,0.3),(0,1),(1,-0.4)]全部槽位存在；另一个普通Jacobian=[(3,1),(2,0.7)]恰缺(2,3)单槽。两条普通行与两条等式交错，覆盖留Schur的行选择及原等式乘子索引。完整KKT最大6阶。
2. 3自由度，Jacobian=[(0,0.6),(2,-0.5),(0,0.4)]重复DOF，全部独特槽位仍存在，重复行必须整行留Schur且同DOF贡献相加。另有普通可折行及等式。此测试会暴露Schur RHS scatter用赋值覆盖重复项的旧行为，两backend均须满足相同完整H。
3. 旋转Jacobian=[1,0.2]，曲率1e4和1e8，firstDerivative=1e12，baseGradient为大反向量，但完整gradient=[1,0.2]。解析解=-J/(1+1.04*C)，沿用独立SchurForceBalance门的完整力平衡上限2e-10与5e-8，不用大旧baseGradient归一化残差。
4. 旋转Jacobian=[1,0.2]，C=1e20，gradient=[0.2,-1]与Jacobian垂直。完整算子I+C*JᵀJ严格正定，但显式折入的Double矩阵可丢失I的对角贡献。无需求逆这个已舍入稠密矩阵，解析解x=[-0.2,1]且J*x=0。缺交叉槽模式明确保留原Schur，并验证该方程能解；满槽模式也须得到同解。如果折入因数值条件分解失败，可按最多一次原Schur表达重解同一H，不添加jitter、不改曲率、不提交失败物理帧。两种表达允许浮点差异，逐分量上限2e-14，完整relativeResidual上限2e-12，不要求逐位相同。
5. 满槽情况下普通曲率为0、负数、Infinity或NaN仍须拒绝。不定K0不能被分解表达选择假报为成功。

常规完整H/KKT门：解差2e-12、完整方程绝对残差2e-11、生产relativeResidual上限2e-10。常规fixture规模小且刚度均为个位数至十位数，不设置任意随机矩阵或放宽病态测试。参考矩阵最大6阶，没有压力/时间推进夹具，预计成本不超过1秒，尚未测量。静态git diff --check通过，文件已冻结交主agent统一验证。
