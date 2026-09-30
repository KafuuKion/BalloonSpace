# 旧red补丁在当前生产源码的重新落点说明

下表比较旧patch全文、registry中登记的故障语义和当前production源码。`patch --dry-run`失败仅表示旧hunk上下文无法匹配；需要先按预定数学性质手工重锚并单项验证。

|控制|登记预期故障语义|当前生产源码|判断|
|---|---|---|---|
|R27|窗口CCD的候选带不加位移裕量，预定门W28|`Sources/BalloonWorld2/World.swift:3118-3140`定义windowCandidates及margin筛选，移动窗口调用位于:3401起并传入`displacements[$0].length + shift`|旧补丁来自已移动的早期调用点。语义对应关系仍存在，重锚时需在当前移动窗口候选筛选路径制造不加位移裕量的变异，保持其它窗口候选使用路径不变。|
|R78|下一次outer误复用线搜索第一个试探点而非被接受者装配，预定门W1/W47/W50|`Sources/BalloonWorld2/World.swift:3707-3722`构造trialAssembly并在接受分支写入acceptedAssembly，:3762按reuseAcceptedAssembly选择carried|线搜索结构及临时变量已重构。新变异应直接让下一outer携带非接受试探装配，同时保持接受位置/能量路径，不能机械套用旧的firstTrial局部上下文。|
|R83|材料Jacobian中一个顶点的x与y条目互换，预定门W8/W14/W15/W23/W26/W34/W35/W43/W45/W47/W49/W50|`Sources/BalloonWorld2/Kernel.swift:2919-2935`按每个顶点的自由度索引写入x与y梯度条目|当前仍有独立x/y条目；旧补丁上下文/邻接顺序已变化。重锚可在一个顶点映射中交换分量与自由度关联，需确认语义确实制造原故障并由预定门命中。|

`red-patch-preflight-failures.md`保留这三项原patch全文及dry-run输出。以上“重锚方向”是静态建议，不是新patch、运行结果或red命中证据。
