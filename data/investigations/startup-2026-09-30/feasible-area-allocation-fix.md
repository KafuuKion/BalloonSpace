# 材料可行步长及局部曲率资格检查的分配优化

日期：2026-09-30。主agent依据build4原生堆栈批准后实施。本次只修改Sources/BalloonWorld2/Kernel.swift的3个局部位置，新增Tests/BalloonWorld2Tests/FeasibleAreaAllocationTests.swift，未编译、未运行测试、未提交。

FeasibleAreaStep保留原数组入口及count==3的precondition，转发到6个Vec2的标量入口。edge1/edge2、deltaEdge1/deltaEdge2、a/b/c的运算顺序及所有阈值保持。firstPositiveRoot移除最多2元素的roots数组及filter/min分配，依原插入顺序计算两个根，只考虑严格大于0的根并取最小值。q==0路径、近零c、微小负discriminant截断、0.9安全比例均保持。

Kernel.limitingFeasiblePrediction直接索引每个材料三角形的3点与3个位移，调用标量入口，不再每三角形创建两份3点数组。仍按原materialTriangles顺序遍历，只在local<scale时更新，因此同值第一次限制三角形的index不变。

局部正曲率折入资格检查不再构造Set(row.jacobian.map(dof))，改为在原下三角pair扫描中发现first!=second且DOF相同时立即终止整行资格。缺槽同样立即终止，不继续遍历长gas Jacobian。真正折入发生在所有检查之后，重复DOF或缺槽都整行保留Schur；算术精度资格门及最多一次原Schur分解选择保持。

新增4项短门：固定种子2000组几何输入覆盖大小尺度、初始非法面积与两种取向；线性/近零c/两个正根顺序；近零discriminant舍入、反向及非有限值的旧行为；真实Kernel两三角形的最小scale与首次限制index。参考是保存的旧数组算法，包括旧roots数组/filter/min，不调用新标量方法。标量入口、兼容数组入口及Kernel结果均以Double.bitPattern精确比较，没有放宽误差。输入无需物理推进，预计秒级以内，尚未实测。

原生证据为build4-native-sample.txt：World.solveIsland材料可行步长分支134个inclusive样本，其中包含数组构造、销毁及root数组分配叶栈。这只证明该路径确有成本，不是预计帧率改善百分比。git diff --check通过，源码及测试已冻结交主agent统一构建。
