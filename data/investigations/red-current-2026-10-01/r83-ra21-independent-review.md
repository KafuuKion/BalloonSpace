# R83与RA21当前故障控制语义审查

2026-10-01，GPT-6.1 Sol。只读核对pilot、旧记录和当前生产源码，没有编译、测试、运行App，未修改生产、freeze、registry或测试。结论：两项当前都有有效、可解释的故障检测，但R83的登记中文容易误读，RA21证明的是求解完成与额外拆分合同，不是运动轨迹已经失败。

## 证据范围

当前pilot来源[metadata.json](pilot-compat/metadata.json)，commit为ef259ec5c6b825a2d19b7ad5db07adb997845fe0；Kernel SHA为86db25780f2534d1837ba58f90b4331fc06872b7381049b8dc8bb81465f2aba3，World SHA为8cb0fdb7dd367809f5369b522a2da053f9b8cf6e0159751befaf64ef5eef878d，WorldTests SHA为70e329d838e58f074b1791bd93cbe38ff885667634a90d0bc4f35066e6c8635a。当前生产文件与pilot变异源逐文件diff均只有对应控制hunk。父agent随后将完全未修改的13个base objects重新链接执行W8与HD2，两门通过，exit0，记录[baseline run.log](baseline-pilot/run.log)与[run-result.json](baseline-pilot/run-result.json)。这排除了「变异前基线本来已失败」这一直接混淆。

|门|未修改基线|当前变异|证据含义|
|---|---|---|---|
|W8，联合Schur与独立dense线性解一致|38DOF、16低秩行、48K0行，denseRel=7.919350100045208e-11，relativeResidual=1.5497098904276672e-10|dense相对方向误差0.13279729567938553|错误线性表示被独立DOF dense组装检出|
|HD2，满挤压滑出且无退避|180frames、0retreat、0split，maxSqueeze=0.12783646528808734、endSqueeze=0.01253174466202378|最后的0拆分断言失败，累计2splits|额外拆分合同失败，前面的无退避与滑出恢复断言已通过|

变异原始日志：[R83/run-W8.log](pilot-compat/R83/run-W8.log)、[RA21/run-HD2.log](pilot-compat/RA21/run-HD2.log)。fast pilot在第一个命中门结束，不证明R83其余11个登记门也已在当前源码重验。

## R83：顺序不一致导致K0错槽，不是物理x/y分量交换

[旧hunk原文](red-patch-preflight-failures.md)与[当前hunk](behavior-prototype/phase3-integration-bfd-2026-09-24/math/red-R83.diff)都将第一顶点的`append(dof:b0,value:g.i0.x)`和`append(dof:b0+1,value:g.i0.y)`交换出现次序。DOF与值的配对没有变化。重锚[脚本](reanchor-three-controls.py)与[记录](reanchor-three-controls.json)明确保留原append顺序交换，没有发明新的梯度分量互换。这不应描述为「将x梯度写到y自由度」。

当前真正受损路径是ordinary K0 rows的顺序合同：`Kernel.swift:2918`的triangleJacobianEntries输出i0/i1/i2，每顶点x后y；`makeGlobalRowDOFsUncached`（3454起）独立按同一顶点次序产生DOF列表；`makeGlobalSparsePattern`（3577起）据该列表建立逐pair的rowPairSlots；`solveSparsePositiveDefinite`（3676起）按row.jacobian的索引次序乘值，并直接写入`pattern.rowPairSlots[row.patternIndex]`，没有按entry.dof重新查槽。

只交换前两个Jacobian条目却保持rowDOFs不变，第一对角slot仍是(b0,b0)，却被写入inverseCompliance*g.i0.y*g.i0.y；对应y对角被写入x值平方，跨其他顶点的乘积也进入错槽。对于梯度装配，entry.dof仍正确；对于dense oracle的完整H，它按实际entry.dof双重循环组装，因此同一system的dense矩阵保留真实DOF关联。W8的13.28%方向差异可以由确定的错槽机制解释，不是普通浮点累加次序末位变化。

当前local-curvature fold仍先使用已经填好的K0，再以实际DOF寻找低秩行已有槽并折入，full residual也按真实entry.dof计算。这使该表示合同在当前fold路径上仍然有效，但不能仅凭日志断言「新fold是R83首次或唯一命中的原因」；ordinary rowPairSlots的索引合同在fold前就存在。若同时一致地置换rowDOFs与Jacobian条目，或只置换由DOF查槽的低秩行，数学上的H并不改变，那是另一种等价控制，不是当前R83。

因此R83可以保留为「材料Jacobian条目顺序与预建稀疏pair槽位不一致」的实施故障控制。W8有效证明线性表示与完整H不一致；它不单独证明材料能量导数错误，因为dense oracle使用的是同一个system的Jacobian。是否调整登记措辞由主agent决定，本审查未改registry。

## RA21：禁掉舍入下限收敛，当前额外拆段2次

[RA21 diff](behavior-prototype/phase3-integration-bfd-2026-09-24/math/red-RA21.diff)与实际变异World在3731起一致，只向条件加入恒假的`Double.pi < 3.0`。被禁分支要求：所有线搜索均无接受点、存在摩擦、无bind等式、方向为exact而非predicted、完整步feasibilityScale=1、maximumCorrection不超过原correctionTolerance。它提交完整exact correction并标记converged，原说明是能量已到舍入分辨率、无法取得严格下降。前面另一个包含slipTolerance的收敛分支未禁；禁掉该分支后可走stalled，继而piece拆分重试。RA21没有改变摩擦能量、接触曲率、重力、64outer或精度常量。

HD2（冻结WorldTests.swift:12361起）先检查全程无retreat/普通layer，再检查确实挤压、向右滑出与最终恢复；最后才要求累计splits=0。当前唯一FAIL文本位于最后一条并报告2splits，所以已有运动性断言通过，不能把它改写成「无法滑出」「穿透」或「轨迹物理错误」。故障是可信的收敛终止/有界计算工作量退化。0split是该确定场景的既有合同与红控敏感性，不是所有合法物理场景都应0split的普遍定律。

旧29b328d运行[RA21/run-HD2.log](../island-parallel-2026-09-30/full-fast-20260930-29b328d/RA21/run-HD2.log)明确PASS且splits=0，[timings.tsv](../island-parallel-2026-09-30/full-fast-20260930-29b328d/timings.tsv)记no-kill:HD2。旧[metadata](../island-parallel-2026-09-30/full-fast-20260930-29b328d/metadata.json)和当前metadata的WorldTests SHA相同，RA21 diff SHA也同为ccecb13f355aa3fa7dea8abd143a80e97f1d04af57623de6cc6892a5b477828f；Kernel与World SHA不同。所以当前命中没有靠改HD2断言或加强变异。历史[hold README](../rehaul-2026-09/behavior-prototype/phase3-p3h-hold-2026-09-25/README.md)还记录了更早W61在64outer下不走该分支，后来HD2增加0split检测，说明这项控制确实依赖具体场景是否进入该终止路径。

当前普通dense/Schur表示、局部曲率折入与舍入次序等变化可以使求解路径重新需要该分支，这是推测。现有run.log没有逐outer/line-search状态，无法把旧no-kill到当前2splits归因于某一个具体优化，也无法证明2个split全部各来自哪个outer。本次不新增执行。若主agent需要精确归因，可在隔离副本仅观察首次分歧处的exact/predicted、maximumCorrection/slip、feasibilityScale、energy下降、接受scale与stop；不能为红控方便修改生产停止门。

## 判定

R83当前有效，但应准确归类为稀疏表示次序合同故障，不能宣称x/y物理分量互换。RA21当前有效，证据覆盖已有舍入下限收敛的工作量/完成合同；对运动物理正确性的覆盖仍由HD2其它断言和既有数学门承担。未修改基线两门通过是本次有效性的重要对照。当前两项结果不能推出337项已全通过，亦不能推翻旧RA21在旧源码上no-kill的事实。
