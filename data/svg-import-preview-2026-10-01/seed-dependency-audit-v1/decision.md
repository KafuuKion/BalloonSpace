# 完整SSF种子依赖判定

日期：2026-10-01。只读核对指定交接文档、候选builder、SSF API与生产源码。判定：当前步骤停在本地`standardMeshPrepared`，并非已被外部性能/Notes候选卡住。可继续的本地工作是把完整标准网格输入补齐并接到SSF API；外部候选只约束后续局部物理认证/Notes接口协调，不能作为不实现本地生成流程的理由。

`KeyframeGenerator.makeBalloon`不是完整SSF步骤，也不是求解器运行。它调用`MeshInstantiation.makeRegions`，创建`SoftBalloon`和`GasNetwork`。构造会在新建的局部对象上计算区域面积、环邻接、膜边静息长度、质量、标准气量与气体链接；`GasNetwork.init`还可能根据标准压差回推区域`lambdaStd`和厚度并调用`resetLambdaStd`更新局部静息长度。审查的构造路径没有`substep`、时间循环、文件/网络I/O或全局状态写入。`MeshInstantiation`有可变静态默认配置供`makeRegions`读取，所以结果必须记录并冻结本次材料配置，避免静态默认值变化造成seed漂移。因此，把它用于读取真实气嘴`lambdaStd`、厚度配置与计算后的rest边长是可独立实施的本地方案，但结果是构造器按当前材料合同推导出的字段，不能伪称为物理认证。`KeyframeGenerator.generateMax/generateDeflated`才包含逐帧/子步积分，不应调用。

气嘴语义不能只靠几何端点猜测。标准边界保存有序角色标记、真实`nozzleVertices`、lips、knot、roots和outwardAxis；builder基于这些语义建立气嘴喉道与两侧膜边范围。`RegionPlan`应由显式区域分区和builder映射生成。以该plan调用上述局部构造路径后，`GasNetwork`会以相邻腔压力和气嘴膜长推导实际气嘴标准伸长比，并应用真实材料厚度；`SoftBalloon`的边静息长度从标准边长除以所属区域最终`lambdaStd`生成。由此可导出SSF需要的气嘴材料/rest值，无需外部候选。

提取rest时必须保存完整的boundary边数组，因为SSF合同要求rest长度数量等于boundary顶点数，不能只摘气嘴五段。还需核实唇间闭合边的区域归属与旧算法约定。`makeBalloon`不会调用`SoftBalloon.applyNozzleTransition`；如候选选择调用它，必须把调用及长度写进材料合同，因为它会再次改主体颈根边的rest值。构造所得rest值本身不证明符合历史`rest_edges='deflated'`的语义。

SSF接线尚缺的是本地代码。当前builder候选只返回`Prepared(boundary, plan, interior, mapping, material, budget)`，并让`standardSSFInputBytes()`明确抛`incompleteDerivedFields`。SSF API只接收完整JSON bytes和显式SHA、source/recipe、全量canonical params及limits；它不接收Swift对象，也不构建标准网格。完整种子还须把标准边界/孔环与排序、内部点及MVC/三角、标准点、气嘴/区域ID映射、面积表、rest边长、lambda/material参数按API schema序列化。当前候选声明不生成D/M、Delta、areaTables或rest值。前几类几何和映射已有构造基础；面积表、SSF必需派生项与序列化/API调用桥尚未实现。此处是本地实现缺口，不是等待外部候选。

因此，完整SSF生成应拆为：继续本地完成缺失派生字段与确定性序列化，调用既有`generate_standard_mesh`得到`generatedUncertified`；之后再处理静态/局部认证。外部候选可以是认证或Notes协调的依赖，但SSF种子生成本身可独立推进。API成功也只代表未认证生成，不能标记为认证或可注册资产。

Root复核：上文「完整种子还须面积表」「缺失派生字段后调用generate_standard_mesh」只适用于既有完整资产包装接口，不能推导为计算算法必须先有D/M或65项面积值。ssf_generator_rn3.generate只从旧areaTables读取regionName顺序，真正D/M/Delta及面积值由生成过程得到。新增标准种子应使用真实regionOrder与静态标定rest，另开纯seed入口，不先填占位D/M或面积值去迎合旧包装验证。原只读审查结论保留，以上为更准确的字段消费边界。
