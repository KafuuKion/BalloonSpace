# P3-G连接：阶段检查点（2026-09-26）

基点：`488bad3`。工作分支：`codex/v2-p3g-2026-09-26`。首个本地检查点`f582db0`仅含橡皮筋和贴住；本文件描述后续绑定实现的当前状态。尚未取得P3-G完整证书，不能合入main。

## 已实现

- World内的球球、球窗单向橡皮筋。自然长度取建连时气嘴结中点距离；松弛时无弹簧力；球球连接是恒存island边。窗口端点保留相对窗口左下角偏移，暂时缺席时可把连接标记为不施力而保留记录。
- World内的单高斯锚点贴住。刚度为`40²M`，阻尼由命令显式给出阻尼比。贴住调用现有层级转换，解除贴住回普通层；`disconnect(.all)`保留贴住。
- 永远在一起：成员按整球惯性质量取结中点均值，rest在指定过渡时间按smoothstep降到0；刚度按`max(60²M_red,F_cap/0.5mm)`取值。到达1mm且rest为0后，在段边界改用结中点间的线性等式，残差目标在0.1秒按smoothstep归零。节点合并保留原有精确连接，选中成员断开后剩余成员继续连接。等式走KKT Schur求解，普通低秩行和所有等式行共用一次K0分解；可行seed先投影到等式，再在其质量正交零空间中求接触不等式；各球仍保留独立粒子、拓扑、质量与气室。
- 储能、窗口端点功、连接命令切换、绑定rest目标输入功、等式目标移动输入功、连接阻尼均有账本字段。绑定等式的乘子在已提交终点的隐式目标梯度上反推，用终点乘子乘目标变化登记输入功。

## 已运行的短门

命令：`swiftc -swift-version 6 -Onone -warnings-as-errors -module-cache-path /private/tmp/balloon-p3g-module-cache -framework Accelerate Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift World.swift WorldTests.swift probe/AssetAdapter.swift probe/Metrics.swift candidate-local-inflation/CandidateLocalInflationAdapter.swift candidate-shared-inflation-reference/SharedInflationAdapter.swift -o /private/tmp/balloon-p3g-world-tests`，工作目录为`data/investigations/rehaul-2026-09/behavior-prototype/`。运行`WORLD_TESTS_ONLY='GC1 GC2 GC3 GCS1 GCS2 GCS3 GCS4 W1 W29' /private/tmp/balloon-p3g-world-tests`，10/10通过；Swift6编译带`-warnings-as-errors`。

- GC1局部门：橡皮筋与贴住梯度有限差分，橡皮筋内力和为0，松弛时能量0；绑定KKT与独立稠密求解相差`1.11e-16`，等式残差`9.37e-17m`。
- GC2局部门：建连自然长度0.20m；拉长50mm的储能差`0.001249999999999998J`，预期`0.00125J`；解除所有连接仍保留贴住。绑定建连当时力为0，rest在过渡终点为0，成员断开后两人节点解散。
- GC3局部门：窗口向远离气嘴方向移动10mm时，端点功`9.99970719528691e-05J`，固定终点中心差分预期`9.99970719531795e-05J`。窗口缺席后在原处恢复，储能与端点功均为0，故不引入力跳变；在新位置恢复时，新旧端点储能差进入下一段诊断的`bandWork`，旧位置储能作为开关输入，逐项和与新位置储能相等。
- GCS1短两段试验：两只不同层的小盘以相反初速运动，绑定后第二段切换精确等式，结口残差`6.98e-19m`。含绑定的账本残差`-0.00017724434429876708J`；同输入、未绑定的对照残差约`9.76e-19J`。独立重算两段速度修正损失`Σ½m|v1-v0|²=0.0001107347873306904J`，保守势终点线性化差`Σ[∇Π(x1)·Δx-(Π(x1)-Π(x0))]=0.00006650956264356735J`，两项与残差相加只余`5.68e-12J`；短门要求绝对余量小于`1e-9J`。因此本夹具的账本差为隐式Euler数值耗散，未发现漏记的连接输入功。此结论只覆盖这两个短段，不代替GCD5/GCD6受载门。
- GCS2短数学门：质量为`[2,1]`、绑定等式`x+y=1`、接触不等式`x≥0.8, y≥0.1`时，seed投影为`[0.8000000000000003,0.1999999999999998]`；改为`x≥1.2, y≥0`时判不可行。无绑定路径仍由原投影函数负责，W1逐位对照通过。
- GCS3实际接触短门：两只不同层、同位置的小盘，中心离地10.008mm，半径10mm；绑定第二段已切换精确等式，与地面接触在同一岛`[[0,1]]`求解。两段合计`groundRows=3`，终点结口等式残差`6.61e-19m`，最低地面间隙`9.74e-6m`。不同层仅用于避开尚待P3-C2裁决的成员间气嘴碰撞排除，地面接触未豁免。此门是两段短场景，不代替GCD6长受载门。
- GCS4失败回滚短门：一段静态靠拢后节点尚未切换精确等式；对下一段设置刚性grab且将Newton上限限制到1轮、禁止拆分，得到`outerBudgetExhausted`。切换精确绑定和输入目标只发生在试算副本，失败后位置、速度、历史位置、时间、节点`joined/equalities`和待记开关能量与段前一致，其中物理量按bit pattern逐位比较。
- 局部变异红控：在`phase3-p3g-connections-2026-09-26/math/`运行`python3 run-short-red.py`。`RG5-short`保留靠拢罚函数而不切换精确等式，由GCS3检出；`RGA-rollback`在Newton失败时泄漏试算副本，由GCS4检出。两个变异均单独编译且指定短门FAIL，具体差分留在`red-RG5-short.diff`和`red-RGA-rollback.diff`。`RG5-short`仅是设计RG5「不切精确等式」故障的短代理，尚未复现设计中的弱罚函数系数与GCD6长门；`RGA-rollback`是本轮新增的原子性故障，不计入设计RG1至RG7完整证书。

## 待审查、集成和长门

- 共享气嘴成员间整个气嘴块的碰撞和CCD排除需与P3-C2集成。P3-C2材料包含豁免的帽区边界仍待需求方裁决，本分支不裁定。相同普通层的绑定受载行为目前不能验收。
- 精确等式已与普通低秩行共用一次K0分解；seed的等式和接触不等式联合短门、实际地面接触短门通过。绑定与球球碰撞、窗口压迫及CCD的长门仍待审查，大节点成本未量。
- G.2只给`ζ_b`、松弛激活长度`δ`和贴住阻尼`c_p`的形式，没有产品数值；当前命令要求调用方显式传`dampingRatio`与`activationLength`，不自定默认。
- 球窗连接的窗口缺席由`setConnectionWindowPresent`显式切换，自动接入障碍物快照生命周期留给产品接入。异位恢复只做了单段短门，尚未做设计GC5的30帧恢复门。
- GC1至GC5的局部门不等于设计中的全门。GC2逐帧连续性、GC3端点功随步长收敛和统一账本、GC4联合岛与强制单岛逐位一致、GC5缺席30帧及异位恢复、GCD1至GCD6和RG1至RG7仍待运行。按需求方2026-09-26决定，新增长时间门与全量红控在通知前延期。

下一步：待P3-C2边界裁决后集成共享气嘴排除，并审查绑定与球球碰撞、窗口压迫及CCD。长门保持待验，不提前作为可合入证书。

## 2026-09-27与当前World及P3-C2的集成检查点

在`codex/v2-c2-g-integration-2026-09-27`的C2提交`0b5e602`上应用本分支实现。合并冲突保留当前P3-F收敛阈值、C2共享气嘴掩码、G连接状态和N7不可行证书；有绑定等式的seed仍走联合投影，并把投影空间的零范数或NNLS支撑行映回原始窗口约束，供Q79选择器使用。Swift6 `-warnings-as-errors`编译后，C4、C2K、C6、GC1两门、GC2、GC3、GCS1至GCS4、E4、EF1、N7a至N7c共16/16通过，原始输出为`integrated-c2-g-short-16.log`。这只证明两套接口在这些定向样本中兼容；`bindForever`当前仍只建立G的动态节点，不会自动配置C2的共享气嘴材料掩码，同层动态绑定、窗口受载、GCD5/GCD6和统一红控仍待后续，不把本检查点当作P3-G完整证书。

接续补上带`nozzleMembers`的`bindForever`重载：每位新请求成员带资产中有序`isNozzle`路径及唇顶点，构造和验证C2的结口帽区掩码，再与G绑定节点一同原子提交；旧重载保留纯连接数学场景。拆除成员清理动态组，出生与删除同步C2及G的逐球数组和剩余连接索引。C2G1从不重叠的真实round构型动态注册，核对结口对结口合法、删除一位成员后掩码清理以及再次出生数组对齐；C2G2在同层结口对结口初态做两段求解，节点切为精确等式，结口间距0且材料门合法。连同N1a/N1b、C2K/C4/C6、GCS1/GCS3/GCS4、N7a至N7c共13/13，原始输出`integrated-dynamic-nozzle-13.log`。C2G2从已经合法且对齐的构型开始，不能代替相距0.3m的GCD5、窗口挤压的CD2或GCD6受载；产品连接命令尚未接这个新重载。

集成源码上的RG5-short（不切精确等式）使GCS3变红，RGA-rollback（失败段泄漏试算连接状态）使GCS4变红；两项均编译成功并命中登记门，见`integrated-short-red.log`及`math/red-RG5-short.diff`、`math/red-RGA-rollback.diff`。这些是局部红控，不等于统一全量红控。
