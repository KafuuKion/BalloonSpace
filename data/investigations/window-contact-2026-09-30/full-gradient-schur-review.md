# 完整梯度Schur右端项审查

当前结论：代数改写保持同一完整Hessian和真实梯度，能减少力平衡时基础力与接触行力的巨大相减。该结论由同一标量系统的负控支持，尚未建立原生交互故障已修复的结论。

## 两公式等价

设基础正定矩阵为B，所有普通行与等式行的Jacobian堆叠为J，D的普通行对角为1/C，等式行对角为0。令t的普通分量为firstDerivative，等式分量为0，完整精确梯度g=b+Jᵀt。设r只在等式行存放equalityResidual，普通行为0。两种表达使用同一Schur矩阵M=JB^-1Jᵀ+D。

旧路径：z_b=B^-1b，Mλ_old=Dt+r-Jz_b，d=-z_b-B^-1Jᵀλ_old。

新路径：z_g=B^-1g=z_b+B^-1Jᵀt，λ_new=λ_old-t。由Mλ_new=Mλ_old-Mt=Dt+r-Jz_b-(JB^-1Jᵀt+Dt)=r-Jz_g，得普通右端项-Jz_g，等式右端项equalityResidual-Jz_g。方向d=-z_g-B^-1Jᵀλ_new与旧公式在精确算术下相同。等式分量t=0，所以等式乘子不变，KKT残差的物理意义不变。

此等价以完整gradient确实代表该系统为前提。接触谱行的梯度分解不应成为完整gradient的重组来源，完整gradient直接来自精确能量导数。普通firstDerivative虽不再用于右端项，仍显式校验其有限性。普通曲率正值校验、同一归一化矩阵、等式零逆刚度以及全部能量、CCD和停止标准保留。

## 预测摩擦模型

World.frictionDirection是唯一找到的生产特殊caller：它移除sliding线性斜率后追加预测quadratic。该模型的完整gradient必须同步减去旧slope乘J，加上predictedSlope乘J，predictedSlope=2*scale*slip/epsilon。仅改baseGradient并追加行会留下旧完整gradient，使新解方向不再对应预测模型。

原testPredictionUsesBaseGradientWhenResidualCheckIsDisabled把完整gradient故意留旧，它验证的是原caller实现细节。修正caller后，完整gradient应该是预测模型的实际导数；关闭残差读取只关闭诊断，不能改变解的右端项。新测试同步移除旧线性项与追加预测quadratic，使用独立完整矩阵oracle核对方向，并仍验证诊断值为nan。

## 可复查负控与预定门槛

`gradient-schur-cancellation.py`和对应json保存同一H、真实g及80位Decimal解析真值。B=1、J=1、C=10000、firstDerivative=1e12、baseGradient=-1e12+1、完整g=1全部可精确表达。旧公式方向-0.0001220703125，完整残差绝对值0.2208251953125；完整g公式方向-0.00009999000099991662，完整残差1.66e-13。C=1e8时旧方向0、残差1，新公式残差7.18e-9。仍存在Woodbury解向量抵消，不能宣称任意病态系统均达到机器精度。

新增SchurForceBalanceTests在测试前规定：C1e4解析方向误差2e-14、完整残差2e-10，旧公式残差大于0.1作为硬负控；C1e8相对方向误差与完整残差5e-8，约7位有效数字；普通行与等式混合KKT独立3×3主元消元，方向和约束误差2e-12、完整相对残差2e-9。两个稀疏backend均使用同一门槛。尚未运行时不能称其通过。

## 版本与时间口径

955观测模块保持原Kernel模型，current.v1包含第一轮LAPACK和几何加速但无Core已求解窗口几何字段及完整梯度修复，current.v2包含第二轮两项修复。current.v1的47个对象、8个模块文件和探针实际二进制保存在/tmp/window-contact-current-v1-20260930。当前v2观测源码从当前全部World2源复制后仅增加观测，没有复用955模块骨架。

探针历史cpuSeconds字段实际为Date墙钟差，包含调度与IO，并非进程CPU时钟。原ground与实机采样重叠，不是独占基准；逐外层JSON观测又有额外成本。必须把无观测同输入的独占性能对照与带观测的根因诊断分开。
