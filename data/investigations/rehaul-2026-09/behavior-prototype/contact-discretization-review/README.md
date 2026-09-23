# 共线边拆分的point-edge重复计数反例

本目录只计算一个固定参数的解析例子。取水平边`a=(-1,0)`、`b=(1,0)`，查询点`v=(0,d)`，令`dHat=1e-5m`、`d=dHat/2`，并对每一项固定相同的示例系数`kappa=1N/m`。势垒沿用项目文档中的`b(d)=-(d-dHat)^2*log(d/dHat)`，作用域为`0<d<dHat`。脚本一次计算未拆边与在中点`m=(0,0)`拆成两条共线子边的能量和查询点法向力，结果写入`counterexample.json`。

反例成立的条件是离散势能直接累加每个point-edge项。未拆边贡献一次；拆边后，查询点到两条子边的最近点均为共享端点`m`，距离仍为`d`，两项对查询点的外法向相同。固定同一`kappa`后，拆分算例的势能与查询点法向力均为未拆分算例的2倍。`kappa`只是用于隔离计数的示例值，不是产品参数。该结果不是完整球体的总力，也不是动态实测，更没有调用或模拟Kernel。

复算：`python3 data/investigations/rehaul-2026-09/behavior-prototype/contact-discretization-review/counterexample.py`。

相关构造可参阅[Convergent Incremental Potential Contact，第4节](https://arxiv.org/html/2307.15908v1#S4)。该文以边界积分构造接触势能，曲线节点的积分权重取其相邻参考边长度之和的一半；对单点附近多条近邻边的势垒贡献，另用近似max及相邻节点校正处理，讨论了直接求和造成的重复贡献。这个例子只说明直接point-edge逐项求和的边拆分反例，不表示本项目实现了论文方法。

内部三角细分导致面积份额变化的独立算例见`../custom-shape-readiness/README.md`及其中的`self-contact-area-share-counterexample.py`，此处没有重复运行。决策265状态：解析留档已完成，统一接触模型的具体选择待定；这不是修复或行为验收。
