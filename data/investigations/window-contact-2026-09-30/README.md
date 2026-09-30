# 窗口推动接触调查

任务：2026-09-30用户指出2.0.0build3中拖球压窗口形成直线接触，但拖窗口压球会出现尖点牵拉。当前生产基线提交为`955608d6356656a406f73a9c2e8a39c7d924ce54`。生产源码暂未因本调查修改。

## 合同与实际路径

决策272要求由真实无约束目标y构造严格可行seed z，Newton继续使用y作为惯性目标，最后原子提交全部状态。窗口真实圆角矩形由外包折线表示，SDF只用于宽相。权威文字见`docs/handoff/claude-v2-next-stage-2026-09-23.md:27`。

`World2FixedScene.updateWindows`(2063行起)对稳定窗口调用`World.streamWindow`，从已提交矩形生成下一段两关键帧历史。`previousFrame=nil`、离散跳变、半径或层级变化会导致移除后重插。`World.feasibleSeed`(4558行起)对空间时间路径逐次增加最早事件的局部法向位移约束。`World.advanceSegment`(6050行附近)以z初始化求解，保持y为惯性目标；seed约束没有作为永久弹簧进入Newton能量。拖球和窗口推动都使用`externalContact`的双向边界积分能量，没有读到窗口运动被替换为单点弹簧的生产路径。

seed约束保留事件特征的初始法向间隙而非只确保终点非穿透，其投影只影响该事件涉及的顶点。它可能在大窗口位移时造成较尖的初始化形态，但这目前仅是可检验的疑点，不能据此认定产品根因或修改算法。不能把「最早事件是点」直接解释成「最终接触只由一个点求解」。

## 复现与输出

`WindowContactProbe.swift`通过公开的真实`World2FixedScene`与真实Resources资产运行，未加入Tests。`compile-probe.py`仅链接已存在release对象，不重建产品。基线对象记录在`build-input.json`，其中World2源码mtime没有晚于对象的记录。根agent随后开展的生产性能修改不包含在这些基线对象内。后续如需复测新版，必须先重新构建对象并记录具体版本，不能把复用旧对象的结果当作新版验证。

编译：`python3 data/investigations/window-contact-2026-09-30/compile-probe.py`。分析：`python3 data/investigations/window-contact-2026-09-30/analyze-probe.py`。执行参数为`/tmp/window-contact-probe-20260930 <项目绝对路径> <形状> <法向速度m/s> <推进帧数> <输出绝对路径> <free|pin> <旋转角度> <每帧秒数> <wide|corner> <切向速度m/s> <free|ground> <保持帧数>`。

每个ndjson首行记录输入、完整初始轮廓和窗口矩形，逐帧记录完整轮廓、墙钟耗时、世界时间、接触法向、窗口pair状态、split/freeze/deferral计数，失败即时留档。刚性旋转三态、内部点和气嘴轴，不改变材料、质量、区域面积、拓扑或rest长度。ground模式使用真实重力9.80665m/s²、地面y=0、初始最低点5mm、softness=50、窗口摩擦滑块60、球间摩擦滑块80、真实退避阈值，并明确关闭退避作为几何对照。

报告的「1mm近边带」仅为形态量测，不是物理门槛或验收容差。水平跨度会把两只独立耳尖错误地计为一条长接触线，因此`analyze-probe.py`另计算相邻边端点均在带内的最长连续弧长。原始初始bunny的约159mm横跨度实际上只对应最长约8mm的局部接触段，不能宣称159mm接触面。

早期`bunny-pin-036.ndjson`在质心处调用pin，实际固定的是一个高斯局部锚点而不是质心，它不能当作准静态固定球证据。后来`bunny-pin-036-angle90-dt240.ndjson`改为固定已有最低点，保留前一份原始文件用于追溯。pin仍不是严格刚性固定整个球。

## 已确认的基线与回归缺口

自由球、横向球、有限边/切向移动与较大1/60s输入已经获得真实可运行轨迹，但这些简化自由球场景尚未复现用户截图中的持续尖点形变。推进时气球能够整体移开，不能用其通过来排除地板与窗口挤压情况下的问题。

地面挤压基线：bunny90°完整100帧(40帧下降240mm、60帧保持)，UTC12:34:24至12:35:55，测得逐帧墙钟耗时总计91.137秒，单帧峰6.930秒，保持段中位0.864秒，1次split、0freeze、0deferral。heart90°完整100帧，UTC12:35:55至12:36:49，逐帧墙钟耗时总计53.658秒，单帧峰1.268秒，保持段中位0.706秒，0split/freeze/deferral。heart-90°始于12:36:49，被Ctrl-C中断于第79帧，已跑逐帧墙钟耗时总计34.991秒，保持段中位0.680秒；没有complete记录。此组停止时间只能按开始时间加已累计帧耗时估计约12:37:24，未记录精确结束UTC。每组PID未记录，不能追溯其具体PID。后续runner应显式记录PID、逐帧UTC和中断记录。

ground过程中窗口全部admitted:clear，bunny最长连续1mm近边弧约719mm、heart约497mm，可形成宽接触线。该对照实际复现了极端慢帧，但没有复现截图中的持续尖点。保持段没有split也有约0.7至0.9秒帧耗时，不能把所有慢帧归因于失败后时间细分。

ground队列与root实时碰撞采样存在时间重叠，root native绝对耗时受到并行CPU活动影响，应在性能报告中说明，不能作为无竞争的绝对性能基准。native记录中的outerBudgetExhausted是实际求解失败，与CPU活动造成墙上时间竞争是不同事实。`collision-stack-top.json`由`analyze-probe.py`从native采样的「Sort by top of stack」读取：BoundaryIntegratedContact.evaluate为395样本、solveSparsePositiveDefinite为324、makeGlobalEnergySystem为281、solveIsland为220。它们是顶栈计数，不是耗时百分比，也不与旧静置热点直接合并。

历史`FixedSceneFrameTests.testExperimentalIslandCommitKeepsRealRoundSnapshotReadableDuringWindowIngress`只覆盖round、18mm压入、12个1/240s帧，并允许`contactFrames+retreatFrames>0`通过，没有接触段形态或连续保持判据。phase2的`WindowPushMain.swift`只覆盖round角点与右侧resize。已有通过证据不能推出bunny/heart在窗口与地板间的持续挤压行为已获验收。

Luna当前只读快照`data/investigations/startup-2026-09-30/build3-user-feedback/external-round-1/balloons.json`表明白色id3实际是heart，紫色id1是bunny。该快照id3处于normal层、未退避，诊断报告全窗重叠比约0.0522；这是截图后的快照，不能据此推断截图当时的窗口pair状态。当前IPC未提供完整轮廓和历史窗口轨迹，尚不能精确重放截图。

## 修复边界

暂不建议修改生产seed、接触能量、摩擦或门槛。先取得地面挤压下可重复的错误轨迹，再区分局部seed失效、deferred窗口推动、摩擦切向牵拉与自由避让。修复应保留y惯性目标、严格正间隙、面积和三角可行性以及原子提交合同。主agent负责World中的端点可行性、minimumGap、快照接触计数和精确几何宽相性能优化，本调查不得覆盖这些函数。

## 求解观测模块与64次耗尽复现

`prepare-solver-trace.py`从冻结提交955608d提取全部World2源文件，只有World.swift增加观测输出，差异在`solver-trace.diff`。不新增模型状态字段，不改预算、能量、梯度、接触布局、收敛标准、CCD或提交合同。`compile-solver-trace.py`的单primary-file方案虽然48.7秒成功编译，但链接失败：旧release使用whole-module优化，旧World.o还承载其他文件依赖的泛型特化符号。该失败完整留档于`diagnostic-primary-*`，没有修改或替换生产对象。随后`compile-solver-trace-module.py`进行独立4线程whole-module编译，UTC12:53:39.060至12:54:24.592，全部诊断对象落入/tmp，链接仍使用955的Core对象。诊断没有混入主agent随后写的新World或Kernel加速。

执行`python3 data/investigations/window-contact-2026-09-30/run-solver-trace.py`：22帧bunny横向地面压入，无保持段，PID90088，UTC12:55:49.521至12:55:52.257，2.74秒完成。88个子步求解，lowrank行从1增至331，外部接触181行，摩擦110行，最多25次外层迭代。观测模块与原对象轨迹不逐位相同，22帧最大边界点差2.98e-14m，世界时间、split/freeze/deferral、窗口pair状态相同。该差异必须如实披露，不能称逐字节同轨迹。

执行`python3 data/investigations/window-contact-2026-09-30/run-solver-trace.py 40`：同一955诊断模块，PID1445，UTC13:00:35.048至13:01:05.052，被30秒硬上限正常中断。39个完整帧和第40帧内部观测已增量留档，没有complete记录。原始逐外层输出在`bunny-ground-angle90-036-frame40-trace-outer.ndjson`，处理脚本`analyze-solver-trace.py`，结果`bunny-ground-angle90-036-frame40-trace-summary.json`。该运行在第158号求解中真正触及64次预算：起点世界时间0.6583333333333322秒，h=1/240秒，560个lowrank行、295个外部接触行、189个摩擦行，末次材料最大修正1.1104e-5m，摩擦最大slip修正2.1430e-7m，综合收敛比514.326。随后同一时间起点以h/2重新求解52次收敛，再下一半34次收敛，重现预算耗尽后的时间细分路径。39个完整帧最大边界点差1.765e-9m；观测编译的浮点差异在后期已放大，虽然形态和状态一致，不可以承诺逐位同一数值路径。

预算耗尽后半段不是反复失败回溯：最后35次外层主要接受满步，frictionDirection预测计数为0，没有拒绝试步。综合收敛比在约200至1200间往复，能量每次仍下降约2e-5至3e-5J，实际下降与预测下降比通常0.6至1.2。普通Armijo充分下降条件仍会接受这些步骤，不能把更换回溯接受条件当作已证实修复。

尚未判明该收敛迟缓是接触Hessian的正半定近似导致，还是560行Schur求解的线性精度不足。当前产品关闭线性残差诊断，记录的relativeResidual为nan。下一步需要只观测同一系统的H*d+g残差，并保留100nm材料修正与0.417nm摩擦slip修正标准，再决定是否需要求解方向改进或把局部接触行以等价方式并入稀疏系统。主agent正在实施同一SPD矩阵的Accelerate Cholesky加速，不能把「线性解得更快」自动视为64次外层耗尽已解决。

用户截图尖点与真实native outerBudgetExhausted可能相关：失败帧保留旧物理形态，而实际macOS窗口继续移动。但这是推测，尚无截图当时的完整轮廓、窗口路径和失败帧对应关系，不能以此宣布尖点根因已确认。

## 残差观测准备与实际输入差异

`prepare-solver-trace.py --linear-residual`另生成`diagnostic-residual-sources/`、`solver-residual-trace.diff`与输入元数据，未编译、未运行。该副本仍从955608d完整提取；仅开启同一个线性解的残差读取，并记录`linearResidualNorm`与`relativeLinearResidual`。原已编译观测模块与普通诊断源码保留。Kernel的completeSchurSolve先构造solution，再根据residualCheck计算H*d+g，残差读数不参与World接受条件。

ground探针与用户设置的重力9.80665、softness50、窗口摩擦60、球间摩擦80、最大挤压26.79215835、最大面积亏损29.19254658、退避覆盖阈值0.9055160522相同。探针明确关闭全局退避且body.retreatDisabled=true，而用户实际开启behind退避。探针是单个未经已有形变的真实资产、刚性旋转90°、宽窗口下降240mm、显式ground=0；用户实际是4球7窗、恢复后的大小和姿态、桌面边界。该极端挤压是Newton预算耗尽机制复现，不能当作native原始输入重放。

## 实时窗口与旧物理快照的渲染投影路径

源码已确认：`AppDelegate.swift:1118`在2.x拒绝帧时保留上一个已提交snapshot；`:1680`却把实时latestObstacles.windows交给LayerManager。`BalloonMeshBuffers.swift:54-66`根据snapshot.contactNormals旧记录，只把这些接触顶点按实时窗口SDF与旧法向外投影，位移为-d+0.1mm，相邻无接触记录顶点不做该步。`WorldProductReadings.swift:94-141`的记录来自当前接触能量梯度非零顶点。该代码具备窗口继续运动时局部渲染顶点偏离旧物理几何的机制；具体能否产生截图尖点仍需真实轨迹离线对照，尚未证明截图的每个像素来自该路径。旧窗口不动、拖球时没有同等窗口几何偏差。

`WindowContactProbe.swift`增加`contactDetails`，记录vertex、windowID与normal，输入和物理解法不变。修改前源保存为`WindowContactProbe-before-contact-details.swift`。原955二进制保持；后续当前dirty源码构建对象链接探针必须使用独立路径与标签，不能覆盖旧二进制或标为955精确基线。

## 当前加速对象与渲染反事实对照

当前dirty Release enableTesting对象通过独立`compile-current-probe.py`链接到`/tmp/window-contact-probe-current-20260930`，构建UTC13:17:40.755至13:17:44.016。每个对象SHA256、源码差异与命令留在`current-release-2026-09-30/build.json`和`source-dirty.diff`，旧955二进制保持。22帧运行PID42639，UTC13:17:56.696至13:17:58.716；40帧PID43263，UTC13:18:11.734至13:18:23.019，都完整结束。`analyze-current-probe.py`得22帧逐帧墙钟耗时总计1.524秒、峰0.179秒、最大点差7.49e-15m；40帧逐帧墙钟耗时总计11.240秒、峰2.247秒、最大点差2.66e-9m。与旧955的worldTime、窗口pair、split/freeze/deferral逐帧一致，40帧仍1次split。加速未消除该压力轨迹的预算耗尽细分，仍不能通过2.0性能验收。

`replay-render-projection.py`在不重跑物理的条件下取真实frame1，冻结其物理轮廓和contactDetails，同时把实时窗口推进到frame11的位置(60mm)。这个受控反事实复用生产相同矩形SDF与单点外投影公式，包含Float边界转换，但不包含后续平滑与Metal着色，因此图示是mesh-buffer边界对照。旧记录只有windowID20的vertex16，它在渲染副本移动60.094mm，相邻15/17不动，形成局部尖折；旧轮廓26个点在新窗口内，投影后仍25个。物理轮廓未变。相同窗口位置的真实已求解frame11有10个窗口接触点。数据`render-projection-replay.json`保留完整原与投影轮廓，图`render-projection-replay.svg`可视比较。该证据确认局部渲染假形变的可达代码机制，仍不是用户截图的原始状态重放。

为防生产新增快照字段改变ABI，Core对象与Core/World2模块导入文件已保存至`/tmp/window-contact-core-pre-render-20260930`，逐文件hash在`core-pre-render-manifest.json`。残差观测副本后续只链接该字段前Core，保持与955 World2模型布局兼容，不链接后来新增字段的Core。

## 955完整系统线性残差结果

独立残差模块构建完成UTC13:24:08.789，来源955完整World2副本、观测diff、已保存的快照字段前Core。运行PID55974，UTC13:24:29.389至13:24:59.393，30秒硬上限中断，39完整帧加第40帧部分；原始`bunny-ground-angle90-036-frame40-residual-trace-outer.ndjson`、分析summary与`solver-residual-review.json`保留。solve158再现64次预算耗尽，末次q515.169、材料修正11.110µm、slip214.654nm，完整系统H*d+g绝对范数0.003511、相对范数9.95e-7。末35次相对残差1.73e-8至3.03e-6，绝对范数6.15e-5至0.04534。随后h/2 solve159与160收敛时，相对残差0.07698与1.0805，绝对范数1.01e-6与1.58e-5；梯度很小时相对数可增大，不能只读相对数下结论。完整Schur/Woodbury方向残差并非机器精度，目前不能排除线性求解抵消问题，也尚不能证明其解释全部外层迟缓。普通满步仍下降的事实保留，不能改物理收敛门槛。

性能口径限制：原ground100帧队列与native碰撞采样重叠；原6.930秒与新版2.247秒只能分别报告绝对值，不能计算独占A/B提速比例。独立955普通观测或残差观测都包含逐外层JSON/IO成本，且40帧均30秒截断，不能与无观测当前完整40帧当作同flags性能对照。成本定位与实际无观测独占性能验收应分开。

## 完整梯度Schur右端项候选审查

数学等价条件：普通行完整梯度g=b+Jᵀs，s是firstDerivative；把普通行乘子由旧λ改为λ-s，等式乘子不变，则同一M=JB^-1Jᵀ+diag(1/C,等式0)的普通右端项变为-JB^-1g，等式右端项仍residual-JB^-1g，方向仍解同一H*d=-g及同一等式。完整g来自精确能量梯度，而不是从谱行重新组合。等价路径减少近平衡时base力与谱行力的大数相减，但仍含Woodbury解向量相减，不能承诺任意病态H均消除失准。

生产caller检索仅World.frictionDirection构造预测系统时不更新gradient：移除sliding slope需同步减完整gradient，追加预测quadratic需同步加2*scale*slip/epsilon乘J。其余Kernel/World组装、ground、wall、hand、connection、separation、retreat逐项维护完整gradient；bind等式无势梯度，append零曲率等式合理。现有testPredictionUsesBaseGradientWhenResidualCheckIsDisabled刻意构造旧预测不一致，修caller后应以同步后的完整预测gradient为直解对照。普通行firstDerivative不再参与Schur右端项后，仍应显式拒绝其非有限输入，保持非法输入校验边界。

`gradient-schur-cancellation.py`用同一标量H和真实g检验数值抵消，结果`gradient-schur-cancellation.json`保留80位Decimal真值。B=1、J=1、C=10000、s=1e12、b=-1e12+1、g=1全部可表达，旧d=-0.0001220703125，残差0.2208251953125；完整g改写d=-0.00009999000099991662，残差1.66e-13。C=1e8时旧d=0残差1，新残差7.18e-9。该用例直接支持代数改写的数值意义，尚未证明native预算耗尽得到修复。未改生产、未编译。

## 新增力平衡回归用例

经root分工授权新增`Tests/BalloonWorld2Tests/SchurForceBalanceTests.swift`，两个稀疏backend均验证同一完整系统：C1e4解析方向绝对误差2e-14与残差2e-10，附旧公式残差大于0.1的硬负控；C1e8相对方向与残差5e-8，预定约7位有效数字；普通行与等式行混合系统独立3×3主元消元oracle，方向和约束误差2e-12、完整相对残差2e-9。阈值在运行前规定，未以实测结果反向放宽。仅重写`AcceleratedSchurSolveTests`原prediction函数，以同步移除sliding slope与追加预测quadratic的完整gradient对照独立矩阵解。未修改其他测试函数。当前未自行编译，统一构建由root负责。

已准备但未执行当前dirty完整梯度版本的三个独立脚本：`prepare-current-gradient-residual.py`、`compile-current-gradient-residual-module.py`、`run-current-gradient-residual.py`。它们使用独立源目录、对象目录、二进制和数据名称，生成当前source diff；不得覆盖955观测成果。应在root生产回归完成且构建/测量时段明确后执行。

## 时间字段口径与current.v1对象保存

历史`cpuSeconds`字段由`Date().timeIntervalSince(started)`产生，实际是每帧墙钟时间，计时围绕`scene.step`与帧后统计，随后才序列化并写入NDJSON，因此不含该写盘时间，也未读取进程CPU时钟。为了保持已有原始数据schema可追溯，字段名不改，所有CPU时间含义的旧措辞已更正。summary中的totalCPUSeconds等历史派生字段亦是墙钟值，应读取附加timingMetric说明；这些值不能解释为CPU核使用时长。

current.v1指第一轮LAPACK和几何加速后的已编译对象，尚无Core快照Bool字段和完整梯度Schur修复。其47个对象、8个模块文件与原probe实际二进制完整保存到`/tmp/window-contact-current-v1-20260930`，逐文件hash见`current-v1-object-manifest.json`。它与955模块标签不同，后续不能从955目录选取当前v1基线。当前final4观测副本已经从当前全部World2源码复制再加入仅观测trace，并已保存相对当前源码diff；尚未编译。

current.v2指第二轮生产构建的Core已求解窗口几何标记与完整梯度Schur右端项版本。`compile-full-gradient-probe.py`、`run-full-gradient-probe.py`与`analyze-full-gradient-probe.py`将使用独立`current-full-gradient-2026-09-30`目录和`/tmp/window-contact-probe-full-gradient-20260930`二进制，记录新对象hash与source diff；目前仅准备，等待root统一回归。原current.v1目录、对象与二进制不会覆盖。

## current.v2无观测压力轨迹结果

第二轮统一生产回归由root完成后，独立微编译UTC13:43:58.751至13:44:02.450，仅链接当前47个Core/World2对象及当前模块，元数据逐文件hash位于`current-full-gradient-render/build.json`。40帧无保持运行PID95981，UTC13:44:25.607至13:44:37.581，完整结束。逐帧墙钟总11.356秒，中位0.1487秒，峰frame40为2.264秒，1split、0freeze/deferral。v1独占同输入总11.240秒、峰2.247秒；这一次比较条件相近且均无outer观测，未观察到成本改善，不能据此报告提速。v2与原955最大轮廓点差2.647e-9m，worldTime、窗口pair、split/freeze/deferral逐帧一致。新完整梯度表达改善强力抵消测试，并不自动解决该强压轨迹的外层预算耗尽。需进一步当前dirty残差观测区分数值精度与方向近似问题，尚未开始其编译。

## current.v2完整系统残差与局部折入审查

当前v2残差观测40帧完整结束，PID10822，UTC13:51:59.966至13:52:12.941。近收敛solve154至157绝对残差7e-14至9e-14、相对残差约2e-9至6e-9，验证完整gradient改写解决近平衡的大数相减。solve158仍64次耗尽，末次q523.977、绝对残差0.038142、相对残差1.108e-5；末35次绝对残差范围0.00320至4.1843，相对6.56e-7至2.80e-4。高压大gradient阶段仍有完整系统解方向误差，不能把完整gradient改写当作全部Newton问题已修复。原始轨迹、逐solve summary与`solver-current-gradient-residual-review.json`保留，metadata附740d572源码等价映射且不改原输入记录。

局部正曲率行折入现有K0槽的候选是同一H的不同分解：B_new=B+ΣC JᵀJ，缺槽行继续Schur。Kernel.makeGlobalRowDOFsUncached预建材料边的四DOF与三角形的六DOF全clique，因此单顶点ground、窗接触与边支持friction常可折入，但PP消减的多边组不一定有完整槽。必须逐行查所有下三角pair槽，缺任何一槽整行保留；等式永不折入；重复jacobian DOF直接保留Schur；普通curvature正且有限、firstDerivative有限。完整Hd+g仍按原system及所有原始行算，等式乘子通过remainingOriginalIndices回到原行，不能丢失折入曲率或错位。不得修改columnStarts/rowIndices、扩大矩阵结构、加jitter或改物理/收敛标准。

验证至少包括全槽行与缺一槽行混合、普通和等式交错索引、重复DOF保留、静态pattern数组不变、两个backend对独立完整H/KKT解、强抵消与非法输入拒绝。高曲率旋转xy行可能使新K0数值条件很差，须保留因子化失败边界并用direct oracle验证，不得只凭rank行数减少下结论。

## 四球正常退避合成碰撞探针

新增FourBallCollisionProbe.swift与独立compile-four-ball-probe.py、run-four-ball-probe.py，仅准备尚未编译或运行。场景及真实性边界见[four-ball-collision-probe.md](four-ball-collision-probe.md)。使用build3用户settings、公开grab命令、真实bunny/donut/heart/bunny资产、正常退避和单一硬显示地板，记录实际cross接触行、拒帧和释放恢复。等待root完成build4对象构建并授权独占运行，不把未执行夹具称为验收数据。

四球原unlabelled初始化失败：原夹具漏掉App 2.x authority的uniformGasSettings转换，把已保存cursor充放气偏好直传Facade，makeGasSettings在第一个bare scene即拒绝，尚无物理帧。修正版按生产入口将三项位置转换成nozzle/nozzleRemove/nozzle，并保存原始与生效值；未修改生产门或编译运行。旧失败证据与一致SHA的原Swift副本已保留；新编译/运行脚本拒绝已有目录、二进制及同名raw文件，拟使用build4-valid-settings新标签。
