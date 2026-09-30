# 全局能量系统装配采样复核

## 范围与输入

本复核只分析8730537冻结包的一次3秒、1毫秒间隔采样，不把样本换算成毫秒或调用次数，也不据此宣称长期帧率。解析脚本从`raw.txt`提取Apple独立输出的top-of-stack表、`Kernel.makeGlobalEnergySystem`自身顶部行及该方法直接子帧；同一调用树中父帧与子帧的inclusive样本不相加。源码行仅映射到提交8730537的冻结版本，不能套用到之后改动的Sources。

原始采样SHA-256为`02b9fe398da224b1ab20495fa330b4cf01b409ba2346a4724724d1325094df71`，事件记录SHA-256为`2ce5abfee5ef607780d980c8a7a2e626126e111b76b53bdb53e08c6025768075`。冻结`Kernel.swift`SHA-256为`e03d88aa7beff2587ed532d50dcfc4ee9d187e0106a859337e436e26e656f743`，冻结`World.swift`SHA-256为`106545d2e47dfd0fa9ce54e1dcadb4d3b0757bd491ee899ab2221fd3171256b0`。事件记录确认采样PID为12280，环境变量`BALLOON_WORLD2_COHORT_ASSEMBLY=1`，ping也确认并行装配开启；采样成功，受控App退出码为0，世界和设置文件退出后恢复到原SHA。

## 方法自身顶部样本

Apple的独立top-of-stack表将`Kernel.makeGlobalEnergySystem`列为86个样本。调用树中该方法的终端帧合计87个样本，源码行已映射的帧与无法映射或编译器生成的帧合计为87，因此与Apple表相差1。报告保留这个差异，不用强行校准。另有21个终端样本无法映射到正源码行。下面的行数来自调用树终端帧，不是inclusive父帧计数。

| 冻结源码行 | 该行顶部样本 | 代码位置 |
| --- | ---: | --- |
| 3165 | 14 | 三角压缩材料`compressionResistantEvaluation` |
| 3206 | 24 | 材料阻尼通过`addRow`写入能量行 |
| 3186 | 3 | 三角第二剪切Hessian能量行追加 |
| 3184、3188 | 各1 | 三角第一剪切、行列式Hessian能量行追加 |
| 3257 | 4 | 共享腔体面积Jacobian的`enumerated().compactMap` |
| 3061、3066、3071、3076、3078、3083、3090 | 各1 | 惯性及阻力循环、梯度和基准梯度更新 |
| 3143、3146、3170、3181、3204、3205、3211、3247、3322、3110 | 各1 | 材料循环与梯度/Jacobian组装、面积及接触准备路径 |

按方法自身顶部样本的源码位置汇总，三角材料计算及能量行路径47个，梯度/基准梯度/基准对角线更新11个，能量行追加5个，Jacobian数组构造1个，共享腔体面积路径1个，边界接触准备1个。此处分类是代码位置归类；不能从它推出总耗时占比。最突出的源码顶部样本是材料评估行3165和`addRow`行3206。

## 直接子帧与数组行为

直接子帧只说明在对应采样栈中紧邻该方法帧的被调代码。对三角Hessian能量行追加，行3184的子帧样本分类为数组/集合操作66、Swift数组唯一性或COW操作18、其他直接子帧4、内存分配或移动4；行3186对应77、17、10、0；行3188对应75、19、5、0。对`addRow`行3206，子帧中Swift数组唯一性/COW分类70、其他直接子帧21。分类中的样本数不是调用数，亦不能跨不同栈上下文相加为耗时。它只能指出行追加与数组唯一性检查同时出现在采样栈中，不能仅凭profile确认哪一个数组发生复制，也不能确认复制字节数。

材料评估helper在该方法帧下有32个直接子帧样本，`BoundaryIntegratedContact.evaluate`在冻结行3323下有119个直接子帧样本。这里不把父方法顶部样本与helper子帧相加，也不把子帧样本解释为该helper的调用次数。

## 全局DOF数组的代码路径

冻结`Kernel.swift`第3042、3043、3045行分别以`dofCount`创建`gradient`、`baseGradient`、`baseDiagonal`零填数组，第3046行以`dofCount/2`创建`dragOffDiagonal`。数组是每次body的`makeGlobalEnergySystem`调用本地创建。其初始化行的直接数组/集合子帧样本分别为5、2、1、1；这些数字很小且不证明零填成本是瓶颈。共享腔体分支另在第3245行创建一个`dofCount`长度的临时梯度数组，profile只见1个直接数组/集合子帧样本。

冻结`World.swift`第3328至3333行在每个body调用中传入同一个island布局的`layout.dofCount`和该body的DOF映射；非并行路径第3341至3354行也传相同维度。第3356至3373行将各body结果合并：对后续body逐个遍历全部DOF，累加`gradient`、`baseGradient`及`baseDiagonal`，然后追加能量行。也就是说，源码确有每个body按island总DOF尺寸建局部数组、随后合并的结构。该`Kernel.makeGlobalEnergySystem`专属profile本身没有证明这段跨body零填或合并是热点，也没有给出这段成本的单独采样归因；不要将此结构陈述成性能问题已证实。若后续需要判断，应单独对合并路径作有边界的测量或比较其分配量。

## 可复算文件

`analyze_global_energy_assembly.py`会验证冻结提交文件SHA、profile和事件SHA，再写出`global-energy-assembly-analysis.json`。报告保留Apple collapsed top表与调用树相差1的事实，并在JSON中列出每个终端源码行、原始采样行、直接子帧原始行和栈上下文。复算命令为`python3 data/investigations/cohort-assembly-abba-2026-10-01/native-profile-8730537/analyze_global_energy_assembly.py`。
