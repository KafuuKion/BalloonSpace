# 稀疏K0初始数值buffer候选

状态：data中候选准备完成，生产未应用。未编译或运行Swift、App、IPC或性能测量，Swift测试代码与probe链接兼容性未验证。候选不是已证实的优化，尚没有速度收益数据。

## 基线与范围

基线HEAD为`87305378c22ed039380a589662613958d7df5b3a`。Kernel原SHA为`e03d88aa7beff2587ed532d50dcfc4ee9d187e0106a859337e436e26e656f743`；World原SHA为`106545d2e47dfd0fa9ce54e1dcadb4d3b0757bd491ee899ab2221fd3171256b0`。完整[manifest.json](manifest.json)记录两个候选完整源码、patch、五个测试草稿、独立模块包、13输入trap探针及其SHA。基线Core与World2全部源码也留有SHA，以阻止在其它模块源码已变更时误应用或误比较。原oracle与benchmark源码单独保存在[baseline](baseline/)。

候选完整源码见[candidate/Kernel.swift](candidate/Kernel.swift)和[candidate/World.swift](candidate/World.swift)，合并补丁见[candidate.diff](candidate.diff)。只提取`solveSparsePositiveDefinite`初始values的diagonal、drag及ordinary material rowPair累加至`initialSparseBaseValues`。`buffered=false`保留原Array循环，`buffered=true`以一次`withUnsafeMutableBufferPointer`包住同次序循环。两种模式初始化为相同的0.0数组，保持原`a.value*b.value`乘法与累加顺序、重复slot次序及drag检查位置。

Unsafe buffer写入前逐次明确检查目标slot在buffer.indices内，越界终止，不依赖优化构建中的UnsafeBuffer下标检查。pattern与system来源数组仍用原Array访问。没有预扫描全部索引、改成跳过坏行或补齐缺slot。count0与无效lowRank曲率仍在进入helper前按原顺序早返。对多个字段同时损坏的输入，本准备未证明每种模式在同一条指令或同一错误文本处终止；这里保留的是有界、无越界写入、拒绝非法访问的合同，不把具体trap程序地址列作合同。

局部曲率fold loop、完整Schur completion、Accelerate factor/dense RHS/解算代码、portable解算列代码均经独立文本区域检查逐字节相同，见[static-checks.json](static-checks.json)。没有改gradient，也没有buffer整个fold loop。原Array reference与buffer候选共享其后数值求解代码，不引入另一套物理实现。

World内部`sparseBaseValuesBuffered`默认false，直接Kernel API默认也为false。开关从World主约束求解和摩擦预测求解传入Kernel，WorldConnectionMath的有/无等式两条分支都传递，Kernel两处fold失败递归重试也都保留同一开关。另有只用于数据测试的实际调用observer，参数说明实际helper模式和fold/retry模式；benchmark所有observer保持nil。单Kernel自己的旧step调用仍通过API默认false进入参考路径。没有添加App、scene或IPC开关，实际产品App目前不会主动启用这个World内部候选。

## 同一可执行文件的数学与行为草稿

|测试草稿|预定验证范围|限制|
|---|---|---|
|SparseBaseValueBufferTests|完整helper values逐bit比较；signed zero、NaN payload、极小值、极大值、Infinity、重复slots、空Jacobian、无drag slots时的合法0/-0；count0/无效曲率在坏存储前早返；约束wrapper有/无等式；两backend重试保留模式|未运行；重试用的是indefinite K0，fold尝试和原Schur重试均返回nil，不证明成功回退|
|SparseBufferWorldActivationTests|只保留strip、2+2真实分组、valuesTrace与完整WorldSegmentSolution oracle；两臂cohort都ON，强制微小非零inertialTarget，实际稀疏helper模式必须分别false/true且有调用；实际island与非superseded solve都为2+2|这是段解测试，覆盖positions/path/outer/求解记录；不声称已验证产品App提交与渲染|
|BufferedLocalCurvatureSparseSolveTests|原独立完整矩阵oracle、局部fold、缺slot留Schur、重复DOF、等式混合、舍入保护与非法曲率；两backend、两mode及residual开关结果逐bit一致|reference与candidate分别新建pattern且使用完全相同参数，避免共享portable mutable cache；已有高曲率保护案例走结构/算术筛选，不等于成功factor失败回退|
|BufferedAcceleratedSchurSolveTests|保留原独立pivoted primal/KKT oracle、condition与完整残差预算，331低秩行、12数量级曲率、等式、依赖等式拒绝、非finite RHS、诊断关闭；两backend、两mode逐bit比较|没有放宽任何原oracle容限|
|SparseBufferNilObserverBenchmarkTests|沿用四真实mesh碰撞链；同一可执行文件逐frame交替AB/BA，cohort两臂都ON，只有buffer开关不同，所有observer均nil；逐frame完成、时间、完整结果和全部body状态比较；32帧与600帧可选|32帧是原短场景，没有新增warmup，不应单独推出持续发布率或App手感；600帧为长轨迹，不替代原生产品验收|

本轮只读搜索既有Tests/BalloonWorld2Tests，没有发现明确断言「fold factor失败后成功使用原Schur」的既有gate。因此不宣称已有成功回退覆盖。新nil重试测试证明两次初始数值装配都使用请求模式，静态检查证明两个递归入口均传递开关。成功回退路径的动态证明仍是限制，不能把路径未观察到解释成该分支已通过。

[TrapProbe.swift](harness/TrapProbe.swift)及[run_trap_contract.py](run_trap_contract.py)准备一个隔离raw可执行文件，分别从命令行选择reference/buffered，探测11种边界。仅signed-zero drag无slot允许正常返回；非零或NaN drag无slot、负/上界目标slot、坏drag/material slot、短源数组/rowPairSlots、坏row.patternIndex和空values必须在10秒内异常终止。runner不把timeout或未知情形算合同满足，也不要求两个路径的机器trap地址/信号号码相同。构建与运行尚未执行；raw 13源码输入沿用已验证基线依赖树并替换WorldTests为trap主入口。

[new-path-fault-controls](new-path-fault-controls/)另准备两项有界负控：只在buffer material累加加1e-6，预定helper逐bit门应检出；保留World config=true却传false，预定真实World实际模式门应检出。两项补丁预检成功，尚未编译/执行，不算已完成红控。

## Root复核与后续执行

[root_apply_candidate.py](root_apply_candidate.py)默认只核验全部Core/World2基线SHA、候选SHA和patchSHA；本轮仅执行这个只读模式，输出verified=true/applied=false。Root审核后如显式加`--apply`，才写两个生产Source文件，同时保留before与after核验记录；脚本不写Tests、正式数学镜像或App路径。root可选择只使用候选diff手工应用。测试草稿正式落到Tests时由root处理，本准备不做正式写回。

[root-review-execution-plan.json](root-review-execution-plan.json)列出隔离package测试、trap探针与32/600 benchmark精确命令，各阶段串行运行，先等其它native测量结束。隔离package不声明App target。数值与性能测试启动前设置VECLIB_MAXIMUM_THREADS=1，compile至多4jobs。benchmark仅1个测试进程，内部两臂交替运行，无并发性能工作。

性能假设是初始values多次Array写入的copy-on-write唯一性检查可能造成额外成本。这个候选也增加helper调用、pattern只读传参、显式边界检查及默认nil observer调用检查，是否抵消收益必须实测。观察到linear solve与assembly的inclusive sample数量不能相加或换成优化可消除的CPU占比。离线收益成立后是否接入App开关，由root另行决定；本候选默认false，无产品承诺。
