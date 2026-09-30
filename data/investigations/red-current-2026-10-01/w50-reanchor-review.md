# W50当前数学路径与最小数据测试重锚审查

2026-10-01，GPT-6.1 Sol。只读当前生产、原始数据测试与基线日志。未编译、运行或修改生产/freeze/registry/测试。建议单独更新data-only测试脚本中的6个锚并说明混合来源，保持5个未变锚及所有bitwise断言。建议差异已存[w50-data-harness-reanchor-proposal.diff](w50-data-harness-reanchor-proposal.diff)，尚未应用。源/日志SHA与建议结果SHA见[w50-reanchor-read-evidence.json](w50-reanchor-read-evidence.json)。GS6不在本审查范围，仍需父任务独立解决。

## 原始失败与精确覆盖

[原始W50.log](baseline-all-original/gates/W50.log)先打印全部hash，再在第一个sharedCavity锚比较失败。父任务已补跑未修改基线的portable轨迹，[portable原始run.log](baseline-w50-portable-original/run.log)同样exit1；它仅补缺失轨迹，不能记成W50通过。旧日志全部保留，不合并成已绿。

W50的goldenHashes（冻结WorldTests.swift:3683起）使用round、随机种子20260924、真实组装，合并两种材料、两种面积、两种自身接触的8个system into assembly；压缩材料下分别sharedCavity/localCells、两backend的linear.solution与residualNorm into solve hash；稀疏结构、4组CCD、10帧双球+地面+移动矩形+grab/fill轨迹另外hash。trajectory包含位置/速度/时间/stop/splits、solver行与能量/残差诊断；final-state只取stateHash。所有值都先计算，故first FAIL之后已打印的其它hash仍是合法观测数据。perfScenario每帧要求stopReason.isSuccess，但W50不是完整能量/物理独立oracle。

|键|旧锚|当前未改基线|处理|
|---|---|---|---|
|assembly|2b3e4bcd84041d59|相同|保留1098087|
|solve-accelerate-sharedCavity|5464c19a74d04900|353616f5e3cdd611|重锚|
|solve-accelerate-localCells|345e20fd666d49c7|相同|保留1098087|
|solve-portable-sharedCavity|31c97bc9f4c6726b|61eea77c1dcb6846|重锚|
|solve-portable-localCells|b4b6e4565d4bcdee|相同|保留1098087|
|pattern|7b3175425b6b1ddc|相同|保留1098087|
|ccd|d027237809090675|相同|保留1098087|
|scenario-accelerate|bd5dd938dc201e5f|14d64fcedbc1e973|重锚|
|scenario-final-state-accelerate|d82580b272675955|57722a6e86b889d|重锚|
|scenario-portable|84d5c51196a9ced3|a4360bf18c34dbfe|重锚|
|scenario-final-state-portable|506ee84ce7ed85be|adb9cd30c41546f2|重锚|

## 为什么允许重锚，为什么不能仅改hash就算正确

当前Kernel.solveSparsePositiveDefinite先解完整system.gradient，以full-gradient Schur避免强力抵消，再按eligible槽位折入局部正曲率；completeSchurSolve与完整H residual使用原lowRankRows及等式乘子索引。dense SPD分解改为LAPACK，仍解同一SPD矩阵；高条件行算术eligibility和一次原Schur分解选择保护已单独验证。合法分解顺序与抵消表示不承诺旧bitPattern。旧1098087锚刻画当年的求解路径，不是独立物理真值，因此不能要求生产去恢复旧求解错误/舍入顺序。

但这不是「所有新hash都当然可接受」。assembly与pattern/CCD保持旧值，支持本夹具能量/梯度/结构/CCD没有被随意重写；localCells两backend解也保持旧值，差异集中在shared lowrank路径。shared解hash混合solution与residualNorm，单hash不能量化差异大小；final-statehash确实也变，所以不能只说轨迹诊断文字变化而几何必定不变。当前未改W8独立dense门通过，38DOF/16lowrank/48K0，denseRel=7.919350100045208e-11、full relativeResidual=1.5497098904276672e-10，见[W8.log](baseline-all-original/gates/W8.log)。这提供当前解表示独立证据，不由W50自证。

父任务已有独立AcceleratedSchur、LocalCurvatureSparseSolve、SchurForceBalance及其回归通过，重锚应绑定同一冻结生产SHA和这些门的真实日志，保留两backend、强刚度/力抵消、完整H/KKT oracle、invalid拒绝、残差开关与原等式索引覆盖。不能以一条新hash替代这些数学门。若其中任何门未对应同一生产源或出现失败，先暂停使用新锚计算red命中，不能通过改容差/物理来匹配输出。尤其近抵消的正确full-gradient不可回退为旧baseGradient仅为迎合旧锚。

## 最小建议差异与保持范围

建议diff只改上表6个常量和来源说明/显示名称，不改夹具、LCG、帧数、参数、solver、stop、hash函数、bitwise断言、容差、registry命中门或GOLDEN_BASE分支逻辑。assembly、两个localCells、pattern、CCD保持1098087；两个scenario来源从d17857b更新到2026-10-01未改生产基线，旧d17857b值留在注释与原日志。函数/门ID仍W50，名称清楚说明混合锚。没有建立运行时「接受任意新hash」或自动学习基线框架。

建议差异是针对当前隔离data测试脚本的候选，不直接改freeze。应用由父任务决定；批准后建立独立新harness revision/SHA，复制已批准生产freeze并记录对象、模块、编译选项、选中backend与VECLIB环境。不覆盖原142项失败记录，不在原目录续写成全绿。

## 正确red计数条件

先用新harness和fresh未修改base跑W50两backend，确认全部11个对应锚通过且每次仍使用原定精确比较；再跑完整未改基线，单独处理GS6，所有登记基线门必须通过才能用它们证明故障命中。随后fresh-base fullred重跑，以新harness SHA与生产SHA识别，不能沿用基线已红的W50/GS6失败来计有效命中，也不能把本次142中140PASS写成全绿。以W50为登记门的控制仍须重新观测命中；常量重锚不豁免任何控制。

无需再获取portable hash，父任务已完成原基线portable取数，本审查未运行任何命令测量。现有两个原失败日志和建议diff足够进行父任务审阅。
