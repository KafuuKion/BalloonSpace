# notes大力拖拽接触分解失败诊断

日期：2026-09-21

诊断基线：Kernel提交`025fbb2fcfd33a4e906dcafe3445027211e95e2a`，真实场景输入来自probe提交`6b33b6ea199a27dd7dcc373762fed9b82885239a`。本目录只保存离线诊断输入、结果和临时instrumentation，不修改正式Kernel算法。

## 结论

冻结barrier frame5实际位置后，接触项、材料行、稀疏矩阵值和右端均为有限值。Accelerate稀疏符号分解返回状态0，数值Cholesky返回`SparseStatus_t(rawValue: -1)`，因此`SparseSolve`没有执行，也没有可解释的线性残差。临时关闭缓存并从同一组row重建CSC和符号分解，数值Cholesky仍返回-1。这个失败不是动态稀疏缓存复用错误，也不是组装阶段先产生NaN或Infinity。

失败矩阵中唯一激活接触项是vertex11对edge33-34，实际距离为`6.460985911731963e-14m`。该项进入PSD矩阵的接触二阶系数`kappa*b''`为`1.7714536412377132e18N/m`。不含共享面积rank-one项的稀疏K对角范围为`197.84105880727333...1.7098775468522312e18N/m`，比值为`8.642682955502713e15`。质量对角`m/h²`范围为`0.004069392934106692...2.085180152978777N/m`。该接触二阶系数分别是最大和最小质量对角的`8.495446490352928e17`倍和`4.353115243285251e20`倍。以上数据证明原生数值分解面对极端尺度差；「病态导致Cholesky失败」是与状态和量级一致的解释，但本次没有计算条件数，不能把对角比值当作严格条件数。

当前屏障能量系数`mu2D*dHat²`为`7.394816028131502e-9J`。vertex11的normal材料面积份额`A_v=sum(A_triangle/3)`为`1.0713864330238557e-4m²`，`mu2D*A_v`为`7.922705567247446e-3J`，是现系数的`1.0713864330238556e6`倍。这只提供下一模型判断所需的实际尺度，不证明改用面积权重后一定通过，也没有授权或实施该修改。

## 证据边界

`exact-results.json`是主证据：直接从冻结frame5坐标组装，cached与fresh-no-cache两条记录完全一致。字段`solutionFinite=true`仅表示预分配解缓冲仍为有限零值；数值分解已经失败，求解函数没有运行，不能据此声称得到有限解。`residualFinite=false`表示没有计算残差。

`replay-results.json`是独立重放对照。它复现frame5分解失败，但浮点轨迹使最小gap变成`8.726248801242291e-15m`，所以不用它代替冻结真实位置的主数值。

静态几何仍为0严格交叉、0材料反向且`minJ=0.9351145827468044`，来自probe原始结果，本诊断没有重新定义或放宽这些判据。

## 文件

- `frame5-positions.json`：probe真实barrier frame5冻结坐标。
- `ExactDiagnosticMain.swift`：直接用冻结坐标组装一次失败矩阵。
- `ReplayDiagnosticMain.swift`：从normal状态重放5帧的独立对照。
- `instrumentation.patch`：只读诊断patch，记录有限性、对角范围、接触最大二阶项、原生factor状态，并在失败时用fresh pattern重组一次。
- `exact-results.json`：冻结位置的主结果。
- `replay-results.json`：重放对照结果。

## 实测命令

instrumentation应用、编译和运行在独立scratch中完成，未写回正式Kernel。一行运行命令为：

```bash
mkdir -p /private/tmp/balloon-v2-factor-diagnosis && cp data/investigations/rehaul-2026-09/behavior-prototype/kernel/notes-factorization-diagnosis/frame5-positions.json /private/tmp/balloon-v2-factor-diagnosis/exact-positions.json && cp data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift /private/tmp/balloon-v2-factor-diagnosis/Kernel.swift && patch /private/tmp/balloon-v2-factor-diagnosis/Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/kernel/notes-factorization-diagnosis/instrumentation.patch && swiftc -warnings-as-errors -O -framework Accelerate /private/tmp/balloon-v2-factor-diagnosis/Kernel.swift /private/tmp/balloon-v2-startup/data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift /private/tmp/balloon-v2-startup/data/investigations/rehaul-2026-09/behavior-prototype/probe/Metrics.swift /private/tmp/balloon-v2-startup/data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeOutput.swift /private/tmp/balloon-v2-startup/data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeMain.swift /private/tmp/balloon-v2-startup/data/investigations/rehaul-2026-09/behavior-prototype/candidate-local-inflation/CandidateLocalInflationAdapter.swift /private/tmp/balloon-v2-startup/data/investigations/rehaul-2026-09/behavior-prototype/candidate-shared-inflation-reference/SharedInflationAdapter.swift data/investigations/rehaul-2026-09/behavior-prototype/kernel/notes-factorization-diagnosis/ExactDiagnosticMain.swift -module-cache-path /private/tmp/balloon-v2-factor-diagnosis/module-cache -o /private/tmp/balloon-v2-factor-diagnosis/exact-diagnose && /private/tmp/balloon-v2-factor-diagnosis/exact-diagnose
```

实测输出：`EXACT-DIAG stop=factorizationFailed records=2`。另对归档patch与结果字段执行12项离线断言，`12/12`通过。构建和运行均结束，未启动长跑。
