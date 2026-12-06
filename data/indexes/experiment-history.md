# 历史尝试查询

更新时间：2026-11-16。正式记录集为`experiment-history.jsonl`，本页由`scripts/dev/render_experiment_history.py`生成。

当前169条导航，覆盖物理/接触/窗口及产品/输入/渲染/性能/资产。计划、诊断、汇总和实际尝试按各条类型与来源使用。

## 查询方法

在项目根运行：

```sh
python3 -B scripts/dev/experiment_history.py --query Q82逐顶点参考
python3 -B scripts/dev/experiment_history.py --query gate1 --query sweep0.3
python3 -B scripts/dev/experiment_history.py --field goal --query 1.5.17 --query 移动窗
python3 -B scripts/dev/experiment_history.py --identity c3df95ef7
python3 -B scripts/dev/history_identity.py --path 'PROJECT_STATUS.md#2026-11-07-mac已安全收束并范围提交两包同步仍被审核阻断'
```

`history_identity.py --path`要读 ignored 的`data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/raw/`。本检出没有该目录，运行报 No such file（2026-12-07 实测）。没有时直接在[迁移表](document-history-map.json)里搜锚点，再读`docs/handoff/entry-history-20261116/`里的原字节副本。

可用`--field`限制目标、方法、条件、结论、采用、代码或来源字段；`--case`精确选择ID，`--json`输出结构化结果。默认按文字导航。

源码正文读取用`--source <原路径> --sha256 <版本hash>`；独立旧库身份用`--identity <旧commit> --store legacy`。GitAI保留独立手动恢复入口：`python3 -B scripts/dev/history_identity.py --store gitai`。

[原文与输入读取](../investigations/project-cleanup-audit-20261115/preservation/README.md)、[身份映射审计](../investigations/project-cleanup-audit-20261115/followup-review/history-mapping-review.md)、[全部202个分支发现入口](../investigations/project-cleanup-audit-20261115/followup-review/branch-discovery.md)、[文档历史及原锚点](../../docs/handoff/entry-history-20261116/HISTORY.md)。

旧源码身份、未提交patch和现存载体分别定位。索引中的未知项按原材料保留；零命中可继续沿提交/分支发现层检索。历史研发阈值和旧候选门按原版本解释。

## 逐条导航

### physics:p1-reference-ae

类型：方法版本及条件限定的历史尝试

目标：建立BalloonCore软体内核的A-E数值基准，并核对Swift与Python参考结果。

做法：Compare calibrated latex pressure and ring XPBD trials A-E in Swift against Python reference outputs.

条件：Named A-E numerical reference conditions, early P1 core; not current App behavior.

观察与结论：P1 records say A-E agreed with Python within documented precision and were rerun unchanged after later P2/P3 edits. This is a reference-path numerical check.

采用状态：Historical reference suite; only the reference conditions are covered.

代码身份：["04d035f4ba5595e3d178b27acf4179b25e79ab3c", "84c312e8baeedefc98340c169e2c684f36f80433", "15ff5fb2d460b3aace0822d5f7da08fb4d40792b"]

来源：["docs/physics-algorithm-design.md:1-8,38-69", "data/tests/p1-reference-comparison.md", "docs/handoff/entry-history-20261116/docs/development-guide.md:235"]

待定位：Not current App or user-feel acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:1-8,38-69

### physics:p1-edge-nonlinear-tension

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「形成独立可复核的2D软气球内核、参考A-E和世界物理；之后在实时约束中维护膜、面积、形状、接触及气体。」。本leaf具体检验：检查逐边非线性张力在单轮约束投影下能否分配正确的力平衡。

做法：Apply per-edge nonlinear tension constraints with edge-specific secant stiffness.

条件：Single projection round in high-stiffness regime k*dt^2/m >> 1.

观察与结论：Residual distributed by stiffness instead of force balance; chamber edge lambda ranged from 1 to 2 times mean and pressure diverged at cap.

采用状态：Explicitly excluded in the selected historical design; failure record is documentation only.

来源：["docs/physics-algorithm-design.md:138"]

待定位：Original failure trace not retained.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/physics-algorithm-design.md:138

### physics:p1-perimeter-scalar

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「形成独立可复核的2D软气球内核、参考A-E和世界物理；之后在实时约束中维护膜、面积、形状、接触及气体。」。本leaf具体检验：检查腔级周长约束能否保持光滑扩张而不激发锯齿模态。

做法：Constrain scalar chamber perimeter, sequentially or with coupled 2x2 solve.

条件：Smooth expansion mode and short-wave wrinkle mode, four substeps.

观察与结论：Smooth mode matched analytic pressure, but the area-preserving short-wave perimeter increase mode was excited and diverged within four substeps.

采用状态：Explicitly excluded in the selected historical design.

来源：["docs/physics-algorithm-design.md:138"]

待定位：Original failure data not retained.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/physics-algorithm-design.md:138

### physics:p1-hard-area-equilibrium

类型：方法版本及条件限定的历史尝试

目标：以腔面积平衡约束承载气体可压缩性，避免重复施加气体柔度。

做法：Use gas/material equilibrium A_eq as a zero-compliance hard chamber-area target; do not add separate gas compliance.

条件：Low ambient pressure and shared-vertex throat areas are noted edge cases.

观察与结论：A_eq already contains compressibility; extra compliance double-counts and can weaken at low pressure. Multiple throat area constraints can introduce order residuals and false pressure.

采用状态：Integrated into the historical 1.x design, not a verdict on later shared-cavity models.

来源：["docs/physics-algorithm-design.md:113-115,128"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:113-115,128

### physics:p1-contact-area-order

类型：方法版本及条件限定的历史尝试

目标：确定接触投影与腔面积约束的次序，减少接触导致的腔面积损失。

做法：Compare contact-before-area with contact-after-area projection ordering.

条件：P1 collision scenario using hard area constraints under repeated substeps.

观察与结论：Area retained about 20% when contact ran last versus 94-98% when contact ran first; remainder was attributed to gas compression. Residual penetration remained visible, so render projection was a separate correction.

采用状态：Contact-before-area documented in selected legacy order; does not prove no penetration.

来源：["docs/physics-algorithm-design.md:125-134"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:125-134

### physics:p1-multiscale-spans

类型：方法版本及条件限定的历史尝试

目标：提升膜的局部凹陷刚度，同时保留气球整体形态恢复。

做法：Add coarse-to-fine membrane spans and bending constraints to supply local indentation stiffness.

条件：2cm press response plus legacy regression contexts.

观察与结论：Recorded press force changed from 0.08N to 20N; later decision records use this as local stiffness repair evidence.

采用状态：Integrated as a targeted 1.x change; not all contact or subjective feel passed.

代码身份：["11a4af47418fbb8bdd48df6268185eef5f92b54f"]

来源：["docs/physics-algorithm-design.md:126,140", "docs/handoff/entry-history-20261116/docs/development-guide.md: decision 79"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:126,140

### physics:v1-self-contact-distance

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「修复过软局部形变、气嘴/结口/颈的挤压病态及膜穿越。」。本leaf具体检验：判断正距离自接触规则能否纠正已经穿越的轮廓。

做法：Use positive distance/current separation normal for self-contact response.

条件：Contour vertex-edge pair after crossing by more than capsule radius.

观察与结论：Decision 122 record says penetration becomes nonnegative after crossing and skips; inside band current normal can push further through.

采用状态：Superseded for the described crossing failure by topological test.

来源：["docs/handoff/entry-history-20261116/docs/development-guide.md:512"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/handoff/entry-history-20261116/docs/development-guide.md:512

### physics:v1-self-contact-topological

类型：方法版本及条件限定的历史尝试

目标：用真实轮廓边相交判断并纠正自穿越，避免对合法凹折造假接触。

做法：Detect actual adjacent contour-edge crossing with target edge; accumulate all candidate corrections and apply at frame end; add ring-distance gate.

条件：Folded contours and multi-edge candidate sets; adjacent folds vs actual winding.

观察与结论：Record says outside half-plane tests create false contacts; nearest-edge-only misses crossings; ring-distance 8 avoids treating pressed adjacent folds as winding.

采用状态：Integrated targeted repair, not broad product contact acceptance.

来源：["docs/handoff/entry-history-20261116/docs/development-guide.md:512"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/entry-history-20261116/docs/development-guide.md:512

### physics:v1-window-trigger

类型：方法版本及条件限定的历史尝试

目标：让窗口/球间挤压触发器先观察到真实球间压力和持续形变。

做法：Feed balloon-ball normals into observations; require sustained squeeze and use one squeeze-width ratio threshold across squeeze/cover/crowding retreat.

条件：Six balloons and 90%-cover window; 30Hz window snapshot still part of the path.

观察与结论：Recorded retreat cause changed from cover/crowding to squeeze; body reached area ratio 0.58 before retreat. One-frame snapshot still made first crush abrupt.

采用状态：Targeted 1.x trigger correction; not multiwindow/recovery acceptance.

来源：["docs/handoff/entry-history-20261116/docs/development-guide.md:533-536"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/entry-history-20261116/docs/development-guide.md:533-536

### physics:v1-window-drift

类型：方法版本及条件限定的历史尝试

目标：修正窗口遮挡退避时的逃逸方向和刚体运动，避免球被位置校正推回。

做法：Choose only in-bounds escape directions; if none exist, do not push against inertia; clamp deformation speed separately from rigid-body speed.

条件：Actual screen bounds, window covering 96%, 1.2m/s throw, with no-window path as control.

观察与结论：Reported full-screen case advanced about 628mm after correction versus 635mm no-window; earlier position correction caused drift despite matched velocity.

采用状态：Specific retreat path repair; ordinary window compression still separate.

来源：["docs/handoff/entry-history-20261116/docs/development-guide.md:562-563"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/entry-history-20261116/docs/development-guide.md:562-563

### physics:v2-legacy-area-target

类型：方法版本及条件限定的历史尝试

目标：评估保留legacy静息边长的2.x候选能否通过真实资产短场景。

做法：Retain legacy unstretched edge lengths and asset-area target.

条件：12 short scenes.

观察与结论：8/12 failed; cannot be the 2.x behavior candidate.

采用状态：Rejected for that candidate epoch only.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:7"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:7

### physics:v2-normal-rest-counterfactual

类型：方法版本及条件限定的历史尝试

目标：隔离normal真实静息长度对首候选漂移和交叉的影响。

做法：Change only membrane and neck rest lengths to actual normal geometry, holding other conditions and budget fixed.

条件：Round/Treble, 60 normal frames without gravity.

观察与结论：0 new true crossings; rigid-motion-removed RMS peaks 0.170/0.298mm. Supports limited diagnosis of legacy prestress contribution, not static equilibrium or full behavior.

采用状态：Diagnostic only.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:9"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:9

### physics:v2-normal-slack

类型：方法版本及条件限定的历史尝试

目标：验证单向抗拉膜和随充气激活弯曲刚度能否保住normal形态并支持颈部充盈。

做法：Make membrane and neck tension-only, knot bidirectional elastic, fill smoothly activates bending stiffness.

条件：Round normal-to-fill .6; Treble at t=.133s/fill=.553333.

观察与结论：Round neck length/root width change observed; Treble 2 true hole crossings and hole area fell to 6.17% of initial, stopping invalidTopology.

采用状态：Rejected for that candidate; report explicitly rejects hiding with hole-radius cap.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:11", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:19"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:11

### physics:v2-local-shape-short

类型：方法版本及条件限定的历史尝试

目标：验证真实三角网格局部剪切形态能能否产生正常颈变化且保持拓扑。

做法：Replace angle row with per-triangle local 2D shear-shape energy; normal unstressed reference, tension-only membrane; rendered nodes become particles.

条件：Round/Treble real assets; four initial prechecks, fill 0-.6 for 30 steps, no contact.

观察与结论：Four prechecks had no crossing/inversion; neck dimensions grew and Treble hole area +3.96%; math 17/17. Particle/mass/row counts changed, so not a single-factor comparison.

采用状态：Bounded diagnostic only, no material calibration or full cycle.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:13-19"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:13-19

### physics:v2-local-shape-expanded

类型：方法版本及条件限定的历史尝试

目标：检验local-shape在完整放气启动和扩展行为场景中的拓扑与恢复。

做法：Run same per-triangle local-shape model on expanded trajectories.

条件：12 expanded scenes; complete deflated-start cycle; separately 20mm fixed-opposite-end drag for 165 steps.

观察与结论：Expanded set 4/12 completed and 8 stopped invalidTopology; complete no-contact cycle crossed/inverted at first deflated step. Separate Round/Treble drag cases completed with local deformation/decay.

采用状态：Not overall behavior pass; failure cause not isolated.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:31-37"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:31-37

### physics:v2-common-x-fill

类型：方法版本及条件限定的历史尝试

目标：验证共同参考几何X是否能减少首步失败并支持局部填充/拖动形变。

做法：Derive each triangle Dm and target area from same reference X; cancel fill scaling in shape coefficient; do not move physical vertices.

条件：First fill steps and 12 trajectories, roughly 49 seconds; separate fixed-opposite drag controls.

观察与结论：Common X eliminated some first-step failures; normal-Dm same-area Treble still crossed. Expanded set 7 reached last frame, 5 failed; Treble frame3 crossed; all 4 ground scenes failed; isolated drag controls showed local deformation/decay.

采用状态：Research-only; distinct from local-shape and later synchronous material step.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:21-37"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:21-37

### physics:v2-sync-gauss-newton

类型：方法版本及条件限定的历史尝试

目标：验证同一步Gauss-Newton能否改善局部材料候选的收敛与计算耗时。

做法：Use same-step Gauss-Newton and Accelerate sparse Cholesky; reuse structural/symbolic analysis only inside a step.

条件：Treble f3 crossing counterexample and 10 localCells trajectories.

观察与结论：Treble f3 counterexample disappeared; localCells 10/10 reached last frame with zero stalled/failure/cross/invert. Outer CPU roughly halved but wall fell only 4.64%, not frame cost half.

采用状态：Independent data prototype; not product acceptance.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:46-48"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:46-48

### physics:v2-shared-cavity-rank-one

类型：方法版本及条件限定的历史尝试

目标：用单份净面积压力替代逐cell面积能，检验单腔结构和真实形态。

做法：Replace per-cell area energy with one net-area energy, sparse K plus rank-one solve.

条件：Round first three frames; Treble f2 concave body; radial drag not run in that checkpoint.

观察与结论：Round initial frames normal; Treble two outer-body notch crossings, zero material reversal; self-contact cause not isolated.

采用状态：Default-off research method; does not refute single-cavity requirement.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:50", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:22"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:50

### physics:v2-shared-cavity-selfcontact

类型：方法版本及条件限定的历史尝试

目标：在sharedCavity候选中加入自接触/CCD，观察接触和释放路径是否可继续。

做法：Add self-contact/CCD and separately repair static-gap tolerance/cache.

条件：Treble first 2-3 frames; Round/Treble radial drag; sharedCavity+barrier release.

观察与结论：CCD eliminated Treble crossing in first two frames and both shapes completed three frames; sharedCavity radial drags stopped at release f51 (round rank-1 flattening, Treble positive-gap false stop). Cache reuse sped a three-frame local test, not App performance.

采用状态：Local diagnostic only; full shared-cavity gesture remains incomplete.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:52-55"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:52-55

### physics:v2-compression-resistant

类型：方法版本及条件限定的历史尝试

目标：替换材料形态能，检查圆形/treble局部响应能否改善而不使Notes失效。

做法：Replace old shape energy with compression-resistant energy and detF gate.

条件：Round/Treble radial drag 165 frames and inflation first three; Notes fixed-support 200mm force gesture.

观察与结论：Round/Treble drags and early inflation completed without crossing/reversal; Notes disabled branch crossed at f4, barrier stopped factorizationFailed f5, without hold/release.

采用状态：Did not solve Notes behavior; not product default.

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:56-61", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:23"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:56-61

### physics:v2-area-weighted-contact

类型：方法版本及条件限定的历史尝试

目标：改变接触势能面积权重，检验Notes受压拖动的分解问题和轨迹。

做法：Change contact barrier weighting to material-area weighted form, holding compression-resistant/sharedCavity/Notes protocol.

条件：Notes fixed-support 200mm drag, same f5 baseline and later f9; postchecks not run after stop.

观察与结论：Old barrier stopped f5; areaWeightedBarrier stopped f9. Before stop no crossing, but 1010.95N peak grip and 20.219mm follow error; did not finish move/hold/release. Frozen active-contact coefficient about 1.68e18N/m.

采用状态：Not anti-crossing or release pass; unique root cause unknown.

代码身份：["1bd13c6b43855fb1282d354fde93923eb4a43c1f"]

来源：["docs/handoff/v2-behavior-prototype-2026-09-21.md:62-66", "docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-9"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-behavior-prototype-2026-09-21.md:62-66

### physics:v2-contact-schur-freeze

类型：方法版本及条件限定的历史尝试

目标：在固定Notes接触状态下把接触项从大稀疏矩阵分离，验证数值分解。

做法：Keep energy/gradient/PSD approximation but factor sparse K0 separately from active contact and shared-area rows using small Schur system.

条件：Notes frame9 frozen positions, velocity zero, 3 contact rows plus area row.

观察与结论：Original matrix cached/fresh numeric factorization failed; separated K0 and 4x4 system factored, 15/15 checks and finite direction. Numerical representation demonstrated on frozen state only.

采用状态：Bounded numerical result, not dynamic behavior.

代码身份：["726099643e66b5f155c5c958515c5601410502b1"]

来源：["docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-48"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:5-48

### physics:v2-contact-schur-dynamic

类型：方法版本及条件限定的历史尝试

目标：验证冻结帧Schur分离在真实Notes移动、保持、释放路径中是否可用。

做法：Apply same representation in independent prototype without extra iterations, regularization or skipped frames.

条件：Notes 12-frame prefix and 384-frame 200mm move/hold/release; Round/Treble postchecks.

观察与结论：Topology/numerical gates passed; Notes behavior failed: grip moved 54.85mm of 200, peak grip 7257N, hold/release deformation nearly unchanged, 16 outer iterations exhausted.

采用状态：Not a Notes behavior pass; no product adoption.

代码身份：["726099643e66b5f155c5c958515c5601410502b1"]

来源：["docs/handoff/v2-contact-separated-solve-2026-09-22.md:50-58"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:50-58

### physics:v2-contact-distance-precision

类型：方法版本及条件限定的历史尝试

目标：确保接触距离梯度与CCD使用同一个几何法向/距离定义。

做法：Use cross-product interior point-edge distance and perpendicular unit normal; retain direct point-point endpoint distance, leave other model parameters unchanged.

条件：Frozen Notes frame384 Decimal control then dynamic Notes gesture.

观察与结论：Old formula mismatch with CCD geometry was caught; Decimal old 3/3 red, new 3/3 green, math regression 47/47. Dynamic Notes then stalled at hold f42 before release; no new radial/inflation checks.

采用状态：Corrects distance/gradient consistency only, not overall behavior.

来源：["docs/handoff/v2-contact-separated-solve-2026-09-22.md:82-86"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:82-86

### physics:v2-contact-curvature-a-b

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「处理极近接触行与材料/面积项尺度差距造成的分解失败，同时保持原力学模型。」。本leaf具体检验：离线判断补入距离几何曲率是否能改善Notes保持阶段的卡滞。

做法：At frozen f42 state, add analytic 2x2 positive curvature low-rank row with zero first derivative.

条件：One frozen stalled Notes state; proposal not yet dynamically tested in the source excerpt.

观察与结论：Handoff marks approved offline A/B design and explicitly says no new dynamic result at that point.

采用状态：Outcome unknown beyond that dated evidence; do not label pass/fail.

来源：["docs/handoff/v2-contact-separated-solve-2026-09-22.md:86"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/handoff/v2-contact-separated-solve-2026-09-22.md:86

### physics:v2-contact-boundary-integral

类型：方法版本及条件限定的历史尝试

目标：构造对边界网格细分更稳健的接触积分，并检查复杂轮廓的有限动态响应。

做法：Replace triangle-area weight and repeated point-edge sum with normal-reference boundary quadrature, shared-vertex correction and full force/Hessian projection.

条件：Fixed h=1e-5m; independent data kernel; Notes 12/384-frame gesture; Round/Treble 165-frame radial + first-three-frame inflation; also free-hang control.

观察与结论：Math 53/53 with two red controls. Bounded trajectories had no stop/cross/invert; Notes follow/hold succeeded in fixed support, but release first frame moved 80.09mm, peak force 7.67N; product feel unaccepted. Product Kernel unchanged.

采用状态：Selected for data prototype only; no product adoption.

代码身份：["41ee6be9b008a785a5a1a6c96466380fd07f1e25"]

来源：["docs/handoff/v2-contact-discretization-review-2026-09-23.md:1-39", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:24-25"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-discretization-review-2026-09-23.md:1-39

### physics:v2-contact-discretization-counterexample

类型：方法版本及条件限定的历史尝试

目标：识别三角网格和边界细分是否改变接触势能的离散权重。

做法：Compare contact barrier weights and point-edge sums under interior-triangle and boundary-edge subdivision; do not swap area weights for edge weights alone.

条件：Same outer geometry with an inserted triangle centroid; separate collinear boundary split and query point within dHat.

观察与结论：Triangle centroid reduced boundary vertex area share to 2/3; midpoint edge split doubled barrier energy/normal force. Formula counterexamples, not dynamic measurements; edge weights alone fix only first dependence.

采用状态：Design constraint, not proven cause of current Notes failure.

来源：["docs/handoff/v2-contact-discretization-review-2026-09-23.md:5-19"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/v2-contact-discretization-review-2026-09-23.md:5-19

### physics:v2-local-fill-linear-transport

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「气球保单腔气体量，同时呈现局部充盈时序和软颈/形态；避免分区重复气压。」。本leaf具体检验：探索单腔气球中局部填充前沿与守恒气体输运的联合求解。

做法：Prototype local-fill gas transport jointly with a linearized local-fill material response.

条件：Notes region graph and specific Q82 trajectories; separate diagnostic allocation and physical World paths.

观察与结论：Records show early transport variants and bounded feedback tests; later source summaries mark local fill sequence evidence but note full cycle failures, so no universal improvement is inferred.

采用状态：Research path; local fill remains default-off in summary.

代码身份：["60ff0150bbf6c7fcd0de498e0628b178edcb8baf", "8b60ccb6d15da0f0a0f9eea5cda8d2ea2160e1ec"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:29"]

待定位：Per-commit pair-specific metrics require reading the linked original handoff; not represented here.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9

### physics:v2-q82-nonlinear-flow

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「气球保单腔气体量，同时呈现局部充盈时序和软颈/形态；避免分区重复气压。」。本leaf具体检验：检验非线性局部填充参考与守恒气流能否产生可接受的充气顺序。

做法：Use nonlinear local-fill material response with conservative gas flow, then probe bounded material feedback.

条件：Notes/Bunny allocation sequences; physical vs allocation replay, different trajectories/rates.

观察与结论：Sequence and allocation evidence exists; a full cycle later failed at seedTriangleInfeasible. These records do not establish complete gas/material closure.

采用状态：Prototype/default-off; not user rejection of the local-fill goal.

代码身份：["a05b21b53ea9e444e4120560fafaffd8c973182f", "a4c5f2545c25cf878bb2a7432d3ba08757180e15", "92b4d9374ca5ff4a568fd1e6acd5074a5d55d62b"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9", "docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:39,65"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9

### physics:v2-q82-world2-adapter

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「气球保单腔气体量，同时呈现局部充盈时序和软颈/形态；避免分区重复气压。」。本leaf具体检验：把Q82分配器适配World2并检查七种资产的输入兼容性。

做法：Port opt-in allocator into World2 and check adapter over seven Q67 assets.

条件：Seven assets/shape adapter checks and a separate full deflation/inflation loop.

观察与结论：Adapter validation and allocator integration do not imply full cycle acceptance; subsequent vent-tail record lists 12 self-contact constraints and continuing red-control run 301/337.

采用状态：Opt-in experimental World2 path; not default product fill.

代码身份：["ec0cd539005d28df9a5cb641264721339457e199", "98342a68a8fa0de0b4d6adc68feff03771d5982a", "b2b377e82d6df76d2b4f46cc4baa6812099865df"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9", "data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:20"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:5-9

### physics:v2-global-shape-pressure

类型：方法版本及条件限定的历史尝试

目标：分离艺术形态参考和气压面积目标，避免压力路径独自决定孔形与轮廓。

做法：Separate normal-above shape-material reference from raw shape-area target through an explicit global mode.

条件：Round and Treble full 270-frame inflate/deflate cycles; static and three-frame gates separate.

观察与结论：Math 55/55; both cycles zero stop/cross/invert and deflation recovery. Treble hole area increased 70.59% normal-to-max, not the target shrink. User-facing art/feel not accepted.

采用状态：Independent data Kernel; no 1.x/public product API or asset-format change in recorded decision.

代码身份：["9bacaf583f8dbbba2d260d72229ae109a73737ec", "60ce6375c0a09a6bc78c7601fdda35d5ffa0fec9"]

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:987", "docs/handoff/v2-shape-pressure-separation-2026-09-23.md", "docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:1663-1665"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:987

### physics:v2-face-only-neck

类型：方法版本及条件限定的历史尝试

目标：移除重复膜边约束后，检查统一面材料是否能让颈部合理伸长/变宽。

做法：Remove duplicated membrane distance-edge force and use uniform face-triangle material; retain knot cross-edge behavior.

条件：Fixed normal reference, neck/static gate and 12-frame candidate; separate Notes fixed-support release comparison.

观察与结论：限定颈部静态/短循环门通过，face-only方案移除重复膜距离边并保留结口跨边；固定支撑Notes释放数值表现比留边对照更差。产品手感在原文中标记为未验收。

采用状态：Study candidate; not accepted as unified art/physics neck solution.

代码身份：["0e175ea79bc781232cb67e822874e66507982d33", "bca90535e86135eb711f5c2e2a21c2147fdd2cc7"]

来源：["docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:264", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:26", "docs/handoff/v2-membrane-energy-and-pressure-2026-09-23.md"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:264

### physics:v2-n4-f1-f4-recovery

类型：方法版本及条件限定的历史尝试

目标：让移动窗口下的World2接触失败可局部拆分、延后接触并恢复。

做法：Join contact islands and recover infeasible moving-window interactions via local splitting, frozen-island dissipation, deferred contact re-admission and aligned reference rebuild.

条件：Actual two-window movement, 20mm/frame path, retreat and return; separate low-level fixtures and product freeze events.

观察与结论：Mechanisms and some cover-away/reapproach recovery exist; in recorded real path windows intersected by 35.477507mm and return contact stayed empty. Product had 24 continuous freezes without real F4 trigger.

采用状态：Mechanism completion/low-level tests are not whole recovery acceptance; project summary records experiment/default-off scope.

代码身份：["1cec703bcfc5b797caf7ff01d43f4a72b3be0d5f", "0e4e08393296e2c2feb3d605cd0b24cc9a9dcc6d", "61c14c2ed4b44473697117abd319010704066c5e"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:11-15", "data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:23"]

待定位：Exact N4/F1-F4 handoff closes no broad current product behavior; retained acceptance limitations govern interpretation.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:11-15

### physics:workflow5-rollback

类型：方法版本及条件限定的历史尝试

目标：为失败物理帧提供状态完整的最后回滚机制，避免整世界卡死。

做法：Snapshot Core frame in memory and rollback on failed step as last containment.

条件：Frame-state rollback; JSON snapshot measured ~7.2ms; state coverage and retreat interactions separately considered.

观察与结论：Goal was preventing a failed island from pausing whole world. JSON form was too costly, and omitted-state/early-refusal/layer cases were separate.

采用状态：JSON snapshot route not adopted; rollback must not replace normal contact response.

来源：["docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:35-36", "data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:23"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:35-36

### physics:workflow6-new-window-direct-retreat

类型：方法版本及条件限定的历史尝试

目标：对新窗口深压执行预先退避，同时保留普通浅压的变形时间。

做法：Use direct retreat before solving for high-risk new-window/deep squeeze, with defined no-retreat exception; retire previous appearance ramp.

条件：Explicit user decision about entering window; ordinary shallow squeeze/shape motion remains a distinct requirement.

观察与结论：Authorized risk tradeoff. This does not establish that joint solving is impossible, nor that ordinary squeeze should immediately retreat. User 11/13 complaint predates later build43 and is not a verdict on that later candidate.

采用状态：Scope is the approved high-risk retreat path; normal squeeze behavior still requires evidence.

代码身份：["8f3183ed227c3fc1c941054a064f89f1c2f4e83b"]

来源：["docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:10-12,35", "data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:35"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:10-12,35

### physics:workflow7-zero-distance-gate

类型：方法版本及条件限定的历史尝试

目标：定位零距离自接触和Newton冻结的失败类别。

做法：Pin/diagnose zero-distance self-contact and frozen Newton gate categories.

条件：Flattened balloon, zero-distance self-contact and gate2 freeze diagnostics.

观察与结论：Recorded proposal A did not resolve gate2 and was not merged as a fix; it localized failure categories only.

采用状态：No contact repair or product pass established.

来源：["docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:37", "data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:37"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:37

### physics:v1-water-pressure-accounting

类型：方法版本及条件限定的历史尝试

目标：让按体积计量的水体能正确响应压力、解结排出和多腔流动。

做法：Correct water bookkeeping where liquid volume inventory was paired with gas-mole pressure logic.

条件：Water stored by volume with n=0; nozzle-open discharge and multiple fluid-region surfaces.

观察与结论：Recorded root: equilibriumPressure returned 0 for n<=0, so discharge branch dp>0 never triggered; water did not drain and multiple-region surface did not flow. A targeted suite passed after fix, limited to code regression.

采用状态：Targeted liquid functionality repair; not complete water physics acceptance.

代码身份：["cbb8d6be08973efc02c1b3c64d2ba9528f595265"]

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:decision 199-era liquid track", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:33"]

待定位：Full exact scenario and later accepted scope need the corresponding liquid handoff.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:decision 199-era liquid track

### physics:v2-air-drag

类型：方法版本及条件限定的历史尝试

目标：比较隐式二次空气阻力对Notes释放运动的影响。

做法：Add implicit quadratic air drag to the v2 data kernel.

条件：Notes release scenarios, including short comparisons and 384-frame path; drag coefficient not calibrated by shape.

观察与结论：Later evidence distinguishes mass contribution from drag-only response; drag was not the sole explanation for release support.

采用状态：Research kernel, not proof of user feel or production adoption.

代码身份：["b8f97de72dc249f5d2e7cab55db76f6b5dcbb573"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-71", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:28"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-71

### physics:v2-material-mass-inertia

类型：方法版本及条件限定的历史尝试

目标：按材料区域分配内容物/空气附加质量，检验释放支撑与惯性响应。

做法：Distribute latex, contents and air-added mass using normal material area; remove uniform velocity decay in candidate comparison.

条件：Notes initial state with 30.8432322g recorded normal inertia; four 40-substep comparisons plus 384-frame trajectory; air Cd .47 was a candidate assumption.

观察与结论：First-frame deformation improvement was mainly attributed to mass; long trajectory remained with nonzero endpoint velocity.

采用状态：Prototype comparison only, not real-world parameter calibration.

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-72"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:68-72

### physics:v2-green-strain-dissipation

类型：方法版本及条件限定的历史尝试

目标：构造对有限形变耗散且对纯旋转无耗散的材料内阻。

做法：Use a finite Green-strain-difference dissipation potential intended to be nonnegative and zero for pure rotation.

条件：Counterexample F0=I and F=.8R60 degrees plus Notes trajectory.

观察与结论：Discrete work was positive (+.0864) on the counterexample, so that discretization was rejected.

采用状态：Rejected for this discretization.

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76

### physics:v2-frozen-strain-rate

类型：方法版本及条件限定的历史尝试

目标：用冻结起点应变率构造稳定耗散并检验Notes释放恢复。

做法：Use frozen-start linear strain-rate dissipation with PSD Hessian.

条件：Same counterexample and Notes 40-step/384-frame trajectory; tau0=.04s not calibrated.

观察与结论：Counterexample work negative (-.72); Notes residual speed/deformation improved, but residual velocity remained and peak grip force rose.

采用状态：Bounded research candidate, not 1.x adopted product route.

代码身份：["18601d80a2775d029cb95001d39c5e438816f457"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:73-76

### physics:v2-independent-island-parallelism

类型：方法版本及条件限定的历史尝试

目标：并行独立接触岛以提升多球吞吐，同时保留接触岛内部联合求解。

做法：Parallelize independent contact islands up to cap 4 while keeping each connected contact island jointly solved.

条件：Four-ball paired condition; present/drawable count, World publication and simulation clock are distinct metrics.

观察与结论：Mechanism was integrated/backported; later recorded app stage had presented drawable about29-31/s and World publication about27.5-29.7/s, persistent low speed.

采用状态：Mechanism adopted in that v2.1/b6 candidate; overall performance target remained unmet.

代码身份：["50bf21cc480b3ae62c4bcfbe080d0997d85e9d9e", "07487b0c1aee75603b72ea6744d8ef00692e0b0d"]

来源：["docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:26-29", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:31"]

待定位：Current 1.5.17 source relation requires source pins.

核查范围：existing documented evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/DEEP-HISTORICAL-REVIEW.md:26-29

### physics:perf-cholesky-structure-reuse

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：通过同矩阵结构复用降低重复Cholesky求解成本。

做法：Reuse symbolic/structural factorization for repeated solves.

条件：Fixed-order repeated solve; recorded median cost and field equality.

观察与结论：Fields stayed equal, but fixed-order one-solve median increased 274.55 to 293.61ms; not stable speedup.

采用状态：Not selected as a demonstrated overall improvement.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:36"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:36

### physics:perf-paired-pcg-preconditioner

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：比较PCG、曲率预条件及相关展开对端到端性能的影响。

做法：Use PCG with curvature preconditioning, plus related batch/unroll/flatRHS variants.

条件：Local cost and paired end-to-end checks are separate measurement levels.

观察与结论：Local PCG decreased a local measure by 31.6%, but paired result had no stable gain; batch/unroll had no stable gain and flatRHS regressed.

采用状态：Variants not adopted based on overall evidence.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:40"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:40

### physics:perf-disable-multiscale-curvature

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：通过简化多尺度曲率降低求解时间，并确认姿态/接触形态代价。

做法：Disable multi-scale curvature terms to reduce core solve cost.

条件：Core timing on two measured shape cases; compare resulting contact pose/shape.

观察与结论：Core about 40/38 to 29/31ms, while pose/contact shape changed noticeably; not equivalent and no art/feel acceptance.

采用状态：Not adopted as an equivalent optimization; no permanent technical impossibility claim.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:41"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:41

### physics:perf-grip-2n-cap

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：检查限制抓力是否能缓解极端拖拽滞后而不扩大形变。

做法：Cap grip force to reduce extreme drag stalls.

条件：One-factor kernel candidate and sharp-corner frame measurement.

观察与结论：Extreme following slightly worse and stretch larger; sharp-corner recorded force was already below 2N, so this does not support excessive force as sole cause.

采用状态：Does not explain or solve the broader issue.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:42"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:42

### physics:perf-one-vs-four-substeps

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：在匹配初态下比较单子步和四子步对极端拖拽、接触和耗时的影响。

做法：Compare fewer vs more substeps on matched initial conditions.

条件：Extreme ear drag, shape/contact and core cost on paired setup.

观察与结论：One step made ear rounder and contact/stretch metrics better, but extreme lag persisted; Core cost about 3x higher.

采用状态：No unified performance/feel solution established.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:43"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:43

### physics:perf-stable-factor-feasible-incumbent

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：避免不可行原点污染能量上限，并保留最近可行状态推进接触轨迹。

做法：Correct infeasible-origin energy upper-bound handling and retain feasible incumbent while solving.

条件：397-frame scenario: 300 pre-contact, 20 hold, 30 return, 45 moving-window frames; old 260 prefix control.

观察与结论：Combined repair passed 397 frames and preserved old prefix; default-off and not App squeeze acceptance.

采用状态：Candidate only; default-off.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:39"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:39

### physics:perf-window-pulses

类型：方法版本及条件限定的历史尝试

目标：未单独记录；继承所属路线目标「减少帧尾相互抵消的位置修正，使膜、压力、抓取、接触共同求解。」。本leaf具体检验：改善窗口退避响应，同时避免单脉冲/分相偿还引入位置漂移。

做法：Try pulse/repayment schedules to make retreat response visible.

条件：Single pulse, interrupted grab dual-phase, blind repayment, fixed input.

观察与结论：Recorded new drift: single-pulse endpoint 440.94mm; dual-phase grab interruption 291.28mm; blind repayment reversed 177mm. None adopted.

采用状态：Rejected for those exact response schedules; not a rejection of all window response models.

来源：["docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:37"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：原文未单列该方法变体的独立目标；以上路线目标继承自topic overview，leaf问题由该尝试的方法/条件概括。来源：docs/reviews/external-audit-20261114/CLOUD-SCHEMES-AND-GOALS.md:37

### physics:current-1_5_17-fast-physics-defaults

类型：方法版本及条件限定的历史尝试

目标：记录1.5.17 build43默认物理开关和对应的固定Core验证范围。

做法：Use 1.5.17 release source inputs with numerical material response toggles disabled by default, retaining fast reference path.

条件：Build43 Release; fixed-harness cookie/dual-pair/window tests described in continuation-verification receipt.

观察与结论：Receipts state materialRunResponseDefault=false and numericalConstraintResponseDefault=false; fixed harness measured cookie 277.22, round+bunny184.23, treble+donut95.08 Core-eq fps. These do not imply all physical features or full feel acceptance.

采用状态：User-selected active source baseline; whole handfeel awaits user use per delivery receipt.

代码身份：{"external_source_commit": {"mapped": "c853baa484b33e4fcf14dd9d6d9c0263889e424e", "old": "f175e8d15e709a3cd3a952e0e000af1b58335e35"}, "identity_scope": "348个生产输入相同；两个完整仓库快照各保自身身份。App BuildInfo原revision=acc7c59c7、source_tree_state=dirty，完整候选以生产输入指纹及交付exe身份定位。", "production_input_count": 348, "production_input_fingerprint": "e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a", "production_version": "1.5.17 build43", "promoted_tree_commit": {"mapped": "3a8b386afbd4023933ee13fd1de07ddda8268a10", "old": "c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b"}}

来源：["data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.json:36-40", "data/investigations/external-audit-20261114/solution-a/continuation-verification.json", "data/investigations/external-audit-20261114/solution-a/continuation-delivery.json", "data/investigations/project-cleanup-audit-20261115/FINAL-VERIFICATION.json"]

待定位：Not stated in the cited excerpt; do not infer broader product acceptance.

核查范围：hand-off/audit synthesis; no independent rerun；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.json:36-40

### physics:v2-ssf-authored-tristate-generator

类型：方法版本及条件限定的历史尝试

目标：从单一SVG作者轮廓生成deflated/normal/max三态，并认证孔、颈和网格约束。

做法：Use divergence-flow field integrated over geometry for max area ratio; keep hole shape similar, construct deflated body/neck scales; add standard neck at fallback nozzle point; independently certify triangle orientation, gaps, hole ratio and endpoint constraints.

条件：Seven existing assets plus 11 edited samples; 40 default-stage inputs with a designed U-arm rejection; 18 dynamic 270-frame cycles across seven shapes and two added samples. Actual product runtime did not adopt full generator.

观察与结论：Default static stage 39/40 certified, with syn-uarm intentionally rejected; manual mode passed seven legacy states plus 11 edits; 18 dynamic cycles 0 stop/cross/invert. Two-hole syn-twohole hit areaTableNotMonotonic in legacy keyframe path. Product feel, product-core integration and arbitrary SVG appearance remained unaccepted.

采用状态：Independent data generator/authoring experiment; some normal-neck logic was its only stated 1.x code change, but generator itself was not runtime-integrated.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:994", "docs/handoff/v2-tri-state-reference-ssf-design-2026-09-23.md", "docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md:27"]

待定位：Exact remaining scope of the one 1.x code hunk relative to the current active 1.5.17 source requires source pin comparison.

核查范围：documented candidate evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:994

### physics:q82-p3-d2a-accepted-rate-order

类型：方法版本及条件限定的历史尝试

目标：让单腔气球局部充气顺序跟随明确接受的壳形前沿和气嘴速度。

做法：Use fixed narrow-gap conductance and visible shell-fill front cost 0.08; compare four nozzle speeds and ensure local fill/recompression behavior.

条件：Four inlet speed groups, accepted sequence criterion and standard-rest after 2s.

观察与结论：Sequence, locality, and re-compression gates each 4/4; after reaching standard gas and resting 2s, each speed returned to all-region fill around 0.499-0.505. Historical LF4b second sentence remained failed; new user-accepted sequence superseded that clause, but LF5/LF6/Q72/seven shapes/real mesh remained open.

采用状态：User accepted this specific local sequence direction; isolated prototype, production default unchanged.

来源：["docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:287", "data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:Q82/P3-D2a entry"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:287

### physics:q82-feedback-first-segment

类型：方法版本及条件限定的历史尝试

目标：用受限材料反馈调整真实Notes首段局部填充，降低材料事件功。

做法：Feed constrained material-response gradient back into regional fill allocation.

条件：Real Notes first active inflation segment, 44 regions, five-level constrained graph solve.

观察与结论：One segment passed 1/1 but took 43.899s; feedback physical CPU 17.884444s versus original 4.339212s; material event work 0.001676910 to 0.000195657J and ledger ratio 17.896% to 9.248%, still above 5% and not full LF12.

采用状态：Explicitly default-off, not performance or complete-cycle pass.

来源：["docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:281", "data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:Q82 section around 3464-3472"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:281

### physics:q82-fast-triangle-root

类型：方法版本及条件限定的历史尝试

目标：减少Q82材料斜率中的三角面积求根成本，同时保持填充分配与事件功。

做法：Precompute each triangle three-state signed-area quadratic per half-step while preserving target-area bisection count and region mapping.

条件：Only explicit P3LF_Q82_FAST_TRIANGLE_ROOT=1; real Notes first charge segment; whole seven-shape / clamp equivalence pending.

观察与结论：One-frame segment 1/1; 44-region gradient CPU 14.275120 to 2.279560s; 87-root wall 14.709138 to 2.108624s; event work differed about 2.03e-14J; ledger remained 9.248%, above 5%.

采用状态：Not default; local performance improvement with outstanding equivalence and full-cycle gates.

来源：["docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:283", "data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3462-3468"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:283

### physics:q82-feedback-60-segment-hotstart

类型：方法版本及条件限定的历史尝试

目标：检验热启动反馈能否通过较长初始充气段及材料事件功门。

做法：Run constrained material feedback with warm-start through an initial inflation prefix.

条件：Real Notes first 60 segments only, about 0.25s of cycle.

观察与结论：All 60 submitted and test 1/1, but cumulative event work ratio 5.263020% exceeded 5%; fixture asserts submissions, not ledger. Cannot call LF12 or product pass.

采用状态：Default-off research; ledger threshold not relaxed.

来源：["docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:285", "data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3464-3466"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:285

### physics:q82-seed-retry-full-cycle

类型：方法版本及条件限定的历史尝试

目标：检验从已提交状态重试能否恢复放气尾段的不可行三角种子。

做法：Retry infeasible material triangles from last committed physical state when seed constraints permit.

条件：Old viscosity Notes 24s inflate/deflate cycle; vent-tail around segment2359; 12 seed constraints were present, so guard disallowed rollback.

观察与结论：Full cycle stopped at seedTriangleInfeasible on vent segment2359; rollback count0. Another 60-segment hot-start fill prefix did not cover the vent-tail.

采用状态：Retry method did not fix this recorded full-cycle failure; not a rejection of all seed recovery.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3450,3478-3479", "docs/reviews/external-audit-20261114/HANDOFF-REGISTER.md:285"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3450,3478-3479

### physics:n4-real-20mm-return

类型：方法版本及条件限定的历史尝试

目标：检验双窗20mm/帧深压、回程及F1-F4处理的真实Round轨迹。

做法：Apply F1-F4 moving-window recovery to real Round with two windows; forward squeeze then return.

条件：20mm per frame, 8 approach + 8 return frames, real Round; old diagnostic binary lacked continuous edge-depth readings.

观察与结论：16/16 frames committed. F2/F3 appeared during squeeze but return frames committed with contact list empty; windows intersected each other by 35.477507mm; F4 not reached in that short span.

采用状态：Local path has a return-contact gap; not product no-penetration or recovery acceptance.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480

### physics:n4-real-17p5mm-no-overlap

类型：方法版本及条件限定的历史尝试

目标：检验双窗不相交的17.5mm/帧真实Round压挤轨迹。

做法：Run a lower-speed two-window squeeze where windows do not intersect, with F1-F4 system active.

条件：17.5mm/frame for 8 frames, real Round; forward path, no return segment.

观察与结论：8/8 committed; F1 split occurred 36 times at final frame; Q79/F2/F3/F4 did not trigger. Window gap at final frame 4.522493mm; older binary lacked full continuous geometry diagnostics.

采用状态：Bounded no-overlap forward check only; not a return/recovery result.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3481"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3481

### physics:n4-f3-readmission

类型：方法版本及条件限定的历史尝试

目标：验证窗口短暂离开后F3延后接触能否重新准入并恢复接触。

做法：Temporarily defer contact while infeasible, then readmit after window/body geometry becomes legal.

条件：Window lifted and held, then moved closer by 30mm; contact IDs 10/20 tracked.

观察与结论：After lift and one stationary frame contact was readmitted; re-approach sampled gap about +0.0017mm and contact list returned to 10/20 without refreezing. Separate later case had re-admission but contact list empty.

采用状态：Demonstrates a specific F3 lifecycle transition, not full-window recovery or contact-force sufficiency.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3446-3454"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3446-3454

### physics:n4-f4-threshold

类型：方法版本及条件限定的历史尝试

目标：验证默认连续冻结阈值是否能在真实窗口路径中触发F4恢复。

做法：Trigger reference-aligned rebuild only after same balloon accumulates 24 committed frozen segments.

条件：Real two-window squeeze short paths lasted 8-16 frames; separate low-threshold mechanism tests are not same condition.

观察与结论：20mm run had one freeze segment by frame8 and F4=0; 17.5mm run had none. Low-threshold mechanism gate does not show default-24 real path.

采用状态：Threshold preserved; no F4 real-product pass from those short runs.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480-3483"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:3480-3483

### physics:v1-retreat-handover-dwell

类型：方法版本及条件限定的历史尝试

目标：减少换层闪动并限制退避期间反复换层，同时确认普通接触压缩未被误归因。

做法：Make front/back surface switch atomic and impose .35s minimum dwell for squeeze/crush/cover retreat to stop flicker.

条件：21 offline cases: 3 scenarios x 7 shapes x 30s; separate ordinary-layer squeeze/overlap gap cases.

观察与结论：21-case core values stayed bit-identical; layer switching bound improved in adversarial retest. Deep gap compression to area 0.7%-5.8% occurred in ordinary layer before retreat, so not fixed by handover/dwell. Seventeen-window layout and real device were not tested.

采用状态：Targeted 1.x presentation/retreat correction; ordinary contact compression remains separate.

来源：["data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:898"]

待定位：Not stated in cited excerpt; do not infer broader acceptance.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/LOCAL-SCHEME-SOURCE-CORPUS.md:898

### physics:p1-edge-stretch-equilibrium

类型：方法版本及条件限定的历史尝试

目标：通过平衡拉伸比目标让膜边在放气、受挤压时呈现均匀材料响应。

做法：Target each edge length at L0_e * lambda_eq, with stiffness from latex tangent derivative and chamber/throat-specific equilibrium lambda.

条件：Deflation to uninflated shape over 0.5s under v1.2 and v1.3 parameter sets; P1 edge distribution solver.

观察与结论：Recorded max-edge lambda fell from 7.5 to 3.45 with v1.2; v1.3 gave 4.71, still below lambda_max. This is specific to experiment E and not a generic max-edge guarantee.

采用状态：Part of documented selected P1 route.

来源：["docs/physics-algorithm-design.md:129"]

待定位：No full current 1.5.17 paired reproduction for this exact edge/stretch input.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:129

### physics:p1-per-edge-hard-lambda-cap

类型：方法版本及条件限定的历史尝试

目标：阻止接触固定区域把过量伸长集中到自由膜边。

做法：Apply per-edge lambda hard projection before/after shape matching, contrasted with chamber-mean area bound and render-time clamp.

条件：Contact band pinned by friction while free membrane segments absorb extension; try moving cap projection after shape matching.

观察与结论：Final edge lambda ranged 3.09-8.55; max exceeded lambda_max by 47%; moving cap projection after shape matching did not help. Design retained chamber-mean cap and render clamp; a final tangent-only projection was left for further evaluation.

采用状态：Per-edge hard cap not adopted in that solver path; chamber-level cap and render clamp documented instead.

来源：["docs/physics-algorithm-design.md:136"]

待定位：The proposed tangent-only end-of-substep test has no result in cited text.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/physics-algorithm-design.md:136

### physics:v1-retreat-trigger-combined-paths

类型：方法版本及条件限定的历史尝试

目标：统一挤压、遮盖和拥挤退避路径的阈值含义。

做法：Measure squeezeFraction from free width; use configured squeezeThreshold for retreat severity, while cover/crowding remain structural conditions.

条件：Six-balloon 90%-cover window scenario; compare previous area-cover ratio and hard-coded 6% area deficit with width squeeze.

观察与结论：Recorded cause changed from cover to squeeze; squeeze reached area ratio .58 before retreat in the documented run. This does not address delayed window-snapshot impact at first contact.

采用状态：Integrated 1.x retreat trigger correction in the documented history.

来源：["docs/handoff/entry-history-20261116/docs/development-guide.md:533-536"]

待定位：No complete current multiwindow App test bound to this exact metric in the cited record.

核查范围：documented historical evidence; not rerun in this review；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：docs/handoff/entry-history-20261116/docs/development-guide.md:533-536

### physics:solution-a-1_5_16-step2-suite

类型：方法版本及条件限定的历史尝试

目标：验证Solution A优化候选Checkpoint2固定Core harness中的七族输入、快拖、双球接触和移动窗口场景。

做法：Run release verification harness with four physics substeps per frame on static seven-family gate, Bunny inflation, cookie fast drag, two dual-contact pairs, and moving-window scenario.

条件：README Step2 suite states four physics substeps/frame, harness compiled -O against BalloonCore and OrientationEnvironment; dual treble+donut is 285-vertex Treble and six-chamber Donut; the pair test ran 180 frames. Other deliverables: seven-family static refusal check, Bunny 120-frame inflation, 180-frame cookie drag and round+bunny, moving-window test. README does not attach the Step2 meanFPS field to a separate raw JSON.

观察与结论：README Checkpoint2 release verification summary says VERIFICATION_PASSED, all deliverables passed, zero refusals. For dual treble+donut the displayed field is meanFPS=95.96 (>=50 target); meanFrameMs=10.42ms, p95FrameMs=11.67ms, maxFrameMs=26.18ms, forcedRetreats=0. Round+bunny meanFPS=188.75; cookie fast drag=274.43. The same README identifies packaged Release build42 at later Checkpoint3, but does not explicitly bind this Step2 harness result to a bundle hash.

采用状态：Positive scoped release-harness evidence for this candidate; not full live-user feel or 1.5.17 verification.

代码身份：["7972fcaf1711c1f06c729f20a9a2e2d1b87417de"]

来源：["data/investigations/external-audit-20261114/solution-a/README.md:67-102,105-115", "refs.json / commit metadata for Checkpoint2 identifier"]

待定位：The exact executable/source-tree identity for the Checkpoint2 harness is not separately recorded alongside the displayed 95.96 field in the cited README. The sibling verification-report.json contains Checkpoint6 values (70.87 for Treble+Donut) and must not be substituted for this Checkpoint2 number.

核查范围：reported historical candidate verification; not rerun here；目标来源：README Checkpoint2段明确记录Release Verification Suite及场景；Step2 harness没有单独绑定后续build42包身份。

### physics:solution-a-1_5_16-three-window-crevice

类型：方法版本及条件限定的历史尝试

目标：检验1.5.16 build42三个重叠窗口夹持三球时是否发生锁死或几何爆炸。

做法：Run three overlapping windows with Treble/Bunny/Donut bodies wedged between them and inspect crashes, explosions, lockup and Core time.

条件：300 frames, four substeps/frame, three balloons and three overlapping windows.

观察与结论：No crashes/explosions/lockups; max dimensions .4700 x .4323m; mean Core step 19.09ms (52.4 Core-eq fps), p95 26.48ms. This is a narrowly bounded inter-window crevice test.

采用状态：Passed for this candidate/scenario; not generic moving-window/full recovery or user feel acceptance.

代码身份：["44bdb7a47846944f4a1ace8e158ba1b4caa37305"]

来源：["data/investigations/external-audit-20261114/solution-a/README.md:178-186"]

待定位：Not stated in cited source; no broader acceptance inferred.

核查范围：reported historical candidate verification; not rerun here；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/README.md:178-186

### physics:solution-a-1_5_16-live-cadence

类型：方法版本及条件限定的历史尝试

目标：确认1.5.16 build42实时App能初始化、渲染并持续推进物理tick。

做法：Verify packaged App initializes, remains visible and advances physics ticks in a live process.

条件：Release build42, three live balloons, four substeps/frame; two IPC tick samples two seconds apart.

观察与结论：120 ticks advanced in 2s, reported 60Hz live steady-state cadence; `worldCallsOver300MS=0`, visible and render succeeded. This does not establish long-duration FPS or cover the earlier user feel issues.

采用状态：Live App/cadence check in build42; separate from build43 user acceptance.

代码身份：["44bdb7a47846944f4a1ace8e158ba1b4caa37305"]

来源：["data/investigations/external-audit-20261114/solution-a/README.md:188-196"]

待定位：Not stated in cited source; no broader acceptance inferred.

核查范围：reported historical candidate verification; not rerun here；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/README.md:188-196

### physics:solution-a-1_5_17-build43-continuation

类型：方法版本及条件限定的历史尝试

目标：验证1.5.17 build43在固定Core harness中的七族、抓取、双球和移动窗候选范围。

做法：Run unchanged verification harness after the final narrow reference-backoff previousPositions synchronization change.

条件：1.5.17 release build43; 180-frame drag/dual scenarios, four substeps; fixed 7-family static gate and Bunny inflation; moving-window squeeze path.

观察与结论：Core-eq rates cookie277.22, round+bunny184.23, treble+donut95.08; seven-family static gate had zero refusals, Bunny120-frame inflation zero self-crossings; moving-window scenario retained normal-layer initial contact and retreated after delay with deformation ratio .807. Receipt acceptance: actual drag feel still awaits user use.

采用状态：User-confirmed active source baseline, not whole-handfeel acceptance.

代码身份：{"external_source_commit": {"mapped": "c853baa484b33e4fcf14dd9d6d9c0263889e424e", "old": "f175e8d15e709a3cd3a952e0e000af1b58335e35"}, "identity_scope": "348个生产输入相同；两个完整仓库快照各保自身身份。App BuildInfo原revision=acc7c59c7、source_tree_state=dirty，完整候选以生产输入指纹及交付exe身份定位。", "production_input_count": 348, "production_input_fingerprint": "e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a", "production_version": "1.5.17 build43", "promoted_tree_commit": {"mapped": "3a8b386afbd4023933ee13fd1de07ddda8268a10", "old": "c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b"}}

来源：["data/investigations/external-audit-20261114/solution-a/continuation-summary.json", "data/investigations/external-audit-20261114/solution-a/continuation-verification.json", "data/investigations/external-audit-20261114/solution-a/continuation-delivery.json", "data/investigations/project-cleanup-audit-20261115/FINAL-VERIFICATION.json"]

待定位：Do not equate Core-equivalent harness rate with rendered FPS or with long-duration/App user feel.

核查范围：reported historical candidate verification; not rerun here；目标来源：按所引原文的目标、方法和评价条件概括leaf目标；不构成额外用户验收。来源：data/investigations/external-audit-20261114/solution-a/continuation-summary.json

### physics:solution-a-1_5_16-step6-release-suite

类型：方法版本及条件限定的历史尝试

目标：复核Checkpoint 6修复后的cookie快拖、双球接触、移动窗和explicit-layer交互。

做法：Run verify_solution_a release deliverables after lockup, main-thread contention, material-cache, self-contact and overlap-crevice corrections.

条件：Build BalloonSpace-SVGNextCandidate-1.5.16 Release 42; 180-frame cookie drag and dual-pair harnesses; separate moving-window and R31 layer scenarios.

观察与结论：Cookie drag 215.99 Core-eq fps with 0 lost-grab/0 crossings; round+bunny 136.51, treble+donut 70.87 Core-eq fps, both 0 forced retreats; moving-window and R31 layer cases had 0 forced retreats. This differs from Checkpoint 2 results and the receipts do not establish why rates differ; do not present as direct regression without matching source/input.

采用状态：Positive scoped 1.5.16 Release42 evidence; overall Solution A feel remained open, and later 1.5.17 build43 verification is separate.

代码身份：["44bdb7a47846944f4a1ace8e158ba1b4caa37305"]

来源：["data/investigations/external-audit-20261114/solution-a/README.md:153-176", "data/investigations/external-audit-20261114/solution-a/verification-report.json"]

待定位：Exact reason that Step2 reported 95.96 while Checkpoint6 reported 70.87 for treble+donut is not resolved here; harness/source/input equivalence is not established.

核查范围：reported historical candidate verification; not rerun here；目标来源：直接依据README Checkpoint 6 release verification条目。

### product:svg-preview

类型：尝试或候选，采用状态以status为准

目标：SVG导入现有基础与缺口盘点

做法：盘点balloonc离线轮廓解析和气嘴推测；共享Reader及预览是后续单独接入

条件：开发资产流程；原生App导入需另行接线

观察与结论：具备有限SVG解析与气嘴推测；自定义资产动态目录、存档和认证当时欠缺

采用状态：2026-10-01盘点；独立预览与共享Reader见后继

代码身份：a6f74063a21f

来源：{"manual_navigation_source": "docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md:1-26", "report": "docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md", "review_basis": "10-01基础盘点只证明balloonc有限解析与气嘴建议；共享Reader及独立预览需另参后继条目。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-round

类型：尝试或候选，采用状态以status为准

目标：round静态三态生成器移植

做法：冻结真实round生成与静态认证并改为显式bytes输入

条件：166点无孔round；不含动态物理

观察与结论：正例输出与冻结数据字节一致；v3 C8/C11/C12失败，v3.2适用门及C2通过

采用状态：受控移植，静态证据

代码身份：f25ba659c0a4e0cf6376684e04e6355ddb62880b; 27e858461545

来源：{"manual_navigation_source": "docs/handoff/svg-static-round-reference-port-2026-10-01.md:3-17", "report": "docs/handoff/svg-static-round-reference-port-2026-10-01.md", "review_basis": "10-01冻结round静态参考移植；mesh字节对等，sidecar复制，v3与v3.2认证按原报告区分。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-boundary

类型：尝试或候选，采用状态以status为准

目标：统一标准颈接合

做法：沿主体真实切口及局部坐标接合标准边界

条件：全形状共通气嘴；颈长倍率仅作用颈管

观察与结论：准备阶段记录基线07b68f、切口提交262577；后续说明已完成候选与统一验证，详情须读后继报告

采用状态：历史候选；完整SVG不列2.1卡点

代码身份：07b68f7365a21155ff9acc07d1cc747baffa8bd6; 262577eaf0e7a3e762e20d182bc61cf3488749ba; 8df28712d386

来源：{"manual_navigation_source": "docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md:1-7", "report": "docs/handoff/svg-standard-boundary-next-stage-2026-10-01.md", "review_basis": "此文件是10-01准备及后继提示；实际完成和62项验证见svg-standard-boundary条目。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-single

类型：组件或准备工作

目标：单腔与有孔SVG准备出口

做法：复用外边界和反向孔闭环形成单body及nozzle

条件：Liquid116独立副本，1孔静态准备及一个无孔provider实例

观察与结论：App library构建及provider存取通过；孔样例静态准备通过，孔完整动态生成矩阵未跑

采用状态：独立副本的生成准备接线完成；产品合流及认证待后继

代码身份：generator SHA 9066ea3f21fb53b27628249a19c9521b51f8494fd3a5c1f05d571f22f2387d4b; source SHA c38621fe6451cc6baaf8bab4f6b7d46119a469904048e2d7632d613e9c985698

来源：{"manual_navigation_source": "data/investigations/svg-single-cavity-export-20261028/README.md:3-23", "report": "data/investigations/svg-single-cavity-export-20261028/README.md", "review_basis": "10-28单腔出口两源候选；一次无孔provider和一次孔静态准备，孔完整动态矩阵未跑。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-authoring

类型：尝试或候选，采用状态以status为准

目标：自定义资产运行时与作者流程

做法：集成原生作者流程和可重定位Python/NumPy

条件：历史提交描述及版本记录，实际合流边界待回查

观察与结论：提交标题记载作者流程、资源恢复与Liquid Core集成；具体实现及验收未知

采用状态：提交线索；具体用户验收未知；提交标题与路径为线索，原报告及diff待核

代码身份：81801e951fc7; 311228499379; 856cc5a55002; b592f48106be

来源：{"manual_navigation_source": "/tmp/balloon-history-review/commits.jsonl:None-None", "report": "/tmp/balloon-history-review/commits.jsonl", "review_basis": "只读提交subject与变更路径，尚未核源码diff或原始报告；用户接受与结果按待核。"}

待定位：["仅提交标题和路径清单；源码diff及原始验收记录待核。"]

核查范围：提交元数据与路径样本审阅；线索，非实现验收；自动字段定位仍作为检索线索。

### product:art-loader

类型：尝试或候选，采用状态以status为准

目标：四态艺术资产共享加载

做法：七族D/P/N/MAX可编辑切换并修正资产映射

条件：Blender离散load/bind/close

观察与结论：导航回执记载离散切换可用，连续物理与Unity未验

采用状态：云端回执称旧入口被更准确映射替代；原始验收未独立读取

代码身份：Drive 1wfUbRpildfeSnJnlKpjrzFbJIOJXLlnk

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3-7", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端人工回执的四态离散加载与替代关系；Unity及连续物理未验。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:material-v13

类型：尝试或候选，采用状态以status为准

目标：乳胶材质D/P工厂

做法：透明、彩色透射和轻哑光逐版调整

条件：v13 D/P专属视觉回执，N/MAX未动

观察与结论：回执记载D/P视觉通过；全族和连续物理尚待验证

采用状态：D/P视觉回执通过

代码身份：Drive 1I99FBlxBe8Y_UWWPV31sv1Zo1a5yTRwO

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3-8", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端回执记载v13仅D/P视觉回执通过，N/MAX未动。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:nozzle-3d

类型：尝试或候选，采用状态以status为准

目标：全族共享气嘴与结口

做法：直等宽统一连接；v16局部真结接触

条件：10-21用户统一口径、10-29纠正短粗回退

观察与结论：云端回执称v9过渡沟未消，v16为12次静态IPC、最小腔0.430mm的候选

采用状态：v16候选；用户原话反馈Bunny/Cookie气嘴短粗且偏离已批准通用方案

代码身份：Drive 1ukl0C_Oxno17ePH7L3yHTQbhqdup1V94; 19l5KdnGaWzCIjN33R9hZmt6UK8Bonqwr

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:20-24", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端人工回执记录v9和v16结果；10/29用户消息另从保全载体按SHA恢复。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:3d-bunny

类型：尝试或候选，采用状态以status为准

目标：兔耳先充及软化

做法：统一历史软化及分段材料，比较耳先释放

条件：不同材料/加载历史分别比较；用户撤销普通嘴双耳顺畅要求

观察与结论：人工回执记录一致P/H0全OR耳94.8%/95%；耳厚0.4方案全释放37.48%/37.34%，艺术目标56.35%

采用状态：后继需特殊流程及软化，具体采用未知

代码身份：Drive 1MEcMwj6-kFkn6pzexku-ZLqtRs4shWvi; 1jXQywBsZ6ZuJNV3SSbVIDWAPMiUenHU3

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19-23", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端回执报告的有限结果；特殊充气用户原文从保全载体实际读回；各轮不可混为同一实验。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:3d-recovery

类型：尝试或候选，采用状态以status为准

目标：未来3D软化恢复policy

做法：独立伸长状态、可配置阈值及时间恢复纯函数

条件：不改真实H，不接3D solver；默认可开启

观察与结论：提供Python状态/序列化与恢复决策

采用状态：未来非阻塞模块，未做3D轨迹

代码身份：源码 source/softening_recovery.py

来源：{"manual_navigation_source": "data/investigations/3d-softening-recovery-policy-20261028/README.md:1-13", "report": "data/investigations/3d-softening-recovery-policy-20261028/README.md", "review_basis": "未来3D独立Python状态和序列化policy；未接求解或运行轨迹。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:render-upload

类型：组件或准备工作

目标：Metal上传准备优化

做法：移除无消费者filters副本，法线直复制Metal

条件：同二进制对照，256×256离屏两种采样和六对场景

观察与结论：12对像素、packet、法线和边界一致；advanced省10944B上传和3次分配

采用状态：独立overlay；产品最小patch未作独立完整组合验证

代码身份：base d38c2fe27aeec5a7a72b0c12c96fa4a805e799f8081eb159f4f0344b1af0f7fc; overlay d6f983703aac1847c81d6de739f82e2e21c775e62537ce667e83c86cf6af1222

来源：{"manual_navigation_source": "data/investigations/native-render-overhead-20261016/README.md:3-23", "report": "data/investigations/native-render-overhead-20261016/README.md", "review_basis": "10-16同二进制12对离屏像素/packet检查，具体上传节省和产品patch状态分开。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:render-retry

类型：尝试或候选，采用状态以status为准

目标：发布绘制重试及生命周期门

做法：限定publication调度门及重试

条件：2026-11-04；13项probe使用真实锁/主队列及stub渲染

观察与结论：13项probe通过、Release构建通过；GPU及AppKit生命周期待验

采用状态：候选集成构建；组合生命周期候选隔离

代码身份：base SHA 8aaac50254440544316f81c124d6604878c663873321ae5df68be57fe2d7ca06; new SHA 4e2ff27ff21f35288d1158129b6f39acf91d482100e2dbbe59b4611c4c84ac01

来源：{"manual_navigation_source": "data/investigations/2d-render-retry-native-integration-20261104/README.md:1-7", "report": "data/investigations/2d-render-retry-native-integration-20261104/README.md", "review_basis": "11-04独立接入；13项probe使用stub，Release成功与实际GPU待验分别记录。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:dock-r27

类型：尝试或候选，采用状态以status为准

目标：Dock点击区域回调接线

做法：原生启动绑定WindowTracker并发布给Runtime

条件：实际R27全App；手动Dock点击

观察与结论：7项source-bound控制通过，真实点击仍被气球截获

采用状态：R27失败，R28真实点击用户确认通过

代码身份：AppDelegate db584e89→4f3074e8; Runtime 71d9d024→40036443

来源：{"manual_navigation_source": "data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md:7-19", "report": "data/investigations/native-2d-continuation-20261105/dock-pointer-binding-r27/README.md", "review_basis": "R27真实点击失败与source-bound控制分开；后继R28另有用户回执。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:dock-r28

类型：尝试或候选，采用状态以status为准

目标：Dock表面归属修正

做法：新按下捕获限制在命中表面

条件：2026-11-06 R28指定ChatGPT Dock图标的单次用户手动检查

观察与结论：用户确认Dock点击成功，测试App正常退出

采用状态：该次Dock实测通过

代码身份：R28源码身份见主题README

来源：{"manual_navigation_source": "data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md:3-15", "report": "data/investigations/native-2d-continuation-20261105/dock-surface-ownership-r28/README.md", "review_basis": "R28改变surface归属，用户一次确认；回执保留原话和artifact SHA。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:window-r33

类型：尝试或候选，采用状态以status为准

目标：普通前窗点击保护

做法：从同次CG查询发布独立raw窗口表及过期状态

条件：过滤、内缩、小窗和全屏四类旧漏点；fixture/源码绑定

观察与结论：4类旧漏点复现，12项新检查通过；Release构建成功

采用状态：R33候选构建；真实前窗事件待验

代码身份：World e8353fff; App executable SHA 5cb21e851683805de3f7ee206f864b74c598a4fb4f72a6aa311154e92f2508d3

来源：{"manual_navigation_source": "data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md:1-25", "report": "data/investigations/native-2d-continuation-20261105/foreground-pointer-windows-r33/README.md", "review_basis": "11-06 raw前窗输入表、四项旧缺口、12项新检查和Release构建；无活体事件验收。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-draft-ui

类型：尝试或候选，采用状态以status为准

目标：SVG草稿资料与用户界面

做法：设置页打开独立窗口，保存SVG、有效气嘴选项与修订

条件：10-01，模型/store/reader/preview，隔离原生界面

观察与结论：50项检查及5次有界界面执行通过；完整主App体验待核

采用状态：包含于当时2.1.0 build22，不注册物理世界

代码身份：7ed2f5e; 5a10a7962413

来源：{"manual_navigation_source": "docs/handoff/svg-product-draft-ui-2026-10-01.md:1-17", "report": "docs/handoff/svg-product-draft-ui-2026-10-01.md", "review_basis": "10-01草稿窗口和50检查、5次受控界面执行；build22与真实主App范围分别记录。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-bundle

类型：尝试或候选，采用状态以status为准

目标：SVG候选包完整性和修订存储

做法：bundle摘要绑定文件角色、来源、请求和依赖，原子更新current

条件：人工小网格和opaque数据；固定格式及显式root

观察与结论：86项检查通过；生成、附属语义及认证待完成

采用状态：生产组件已实施，未重包

代码身份：9da6f28; e4ac21eb3be4

来源：{"manual_navigation_source": "docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md:3-15", "report": "docs/handoff/svg-candidate-bundle-and-storage-2026-10-01.md", "review_basis": "10-01候选包完整性与存储已实施、86项测试；生成和认证不继承。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:svg-coordinate

类型：组件或准备工作

目标：SVG输入坐标与面积准备

做法：原始外环减孔净面积归一12英寸圆，bounds中心为原点

条件：尺度与轴转换为Root工程选择；非用户新增口径

观察与结论：62项检查通过；尚未连生成器、存储或附属包

采用状态：组件接入，未重包

代码身份：a87b911824e4

来源：{"manual_navigation_source": "docs/handoff/svg-generation-and-blur-review-2026-10-01.md:3-7", "report": "docs/handoff/svg-generation-and-blur-review-2026-10-01.md", "review_basis": "10-01坐标组件工程口径，62项测试；未连接生成器与候选存储。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:svg-seed

类型：尝试或候选，采用状态以status为准

目标：真实Builder标准种子与静态材料标定

做法：makeBalloon初始化并导出材料、rest与5条气嘴边

条件：真实Swift三种种子；未积分

观察与结论：86项及Python20项通过；真实种子由neck_order/band_infeasible拒绝

采用状态：standardMeshPrepared，未完整生成

代码身份：源码身份详见原文；当时App 7ed2f5e

来源：{"manual_navigation_source": "docs/handoff/svg-standard-seed-2026-10-02.md:1-11", "report": "docs/handoff/svg-standard-seed-2026-10-02.md", "review_basis": "10-02种子静态初始化与86/20项测试；三种真实种子由历史内核拒绝。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-preserving

类型：尝试或候选，采用状态以status为准

目标：保点自动分区与静态管线

做法：固定原点/孔点/44个颈点，约束网格及材料标定后接三态内核

条件：5个真实SVG工程案例；不进行动态积分

观察与结论：94项检查通过；五案例导出并Swift结构读回；宽矩形有明确拒绝

采用状态：内部静态生成入口，未认证未注册

代码身份：1a9aa8e80407；具体输入身份见报告

来源：{"manual_navigation_source": "docs/handoff/svg-independent-static-chain-2026-10-02.md:1-15", "report": "docs/handoff/svg-independent-static-chain-2026-10-02.md", "review_basis": "10-02保点自动分区；94检查、5工程案例和宽矩形拒绝分开。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:blur-public

类型：诊断或来源审查

目标：公开背景模糊配置复核

做法：检查背窗材质、mask、滤镜子层及Core Image层

条件：用户排除屏幕捕获路线

观察与结论：既有公开配置未同时解决系统tint和跨窗可调模糊

采用状态：未接入；等待新公开能力或可复现实证

代码身份：未知

来源：{"manual_navigation_source": "docs/handoff/svg-generation-and-blur-review-2026-10-01.md:3-7", "report": "docs/handoff/svg-generation-and-blur-review-2026-10-01.md", "review_basis": "10-01公开配置复核，无同时满足去tint和可调跨窗模糊的已知方案。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:native-abba

类型：尝试或候选，采用状态以status为准

目标：2.1四球原生启动性能基线

做法：两轮ABBA短启动及按表面presented drawable记录

条件：build2；bunny/donut/heart/bunny；每arm约11秒

观察与结论：诊断开启呈现均值约29至31次每秒、世界发布约27.5至29.7次每秒

采用状态：历史诊断；真实拖动及长稳态未知

代码身份：runner f5873adc8a817def262009d99fa46ea31a1a35ac5fb64ad61c292c1b23a69f66; runner 103b8ae1f3ddc7fbbb9cd80f033c63b7a0b4a14f1c1e959f5bc7c455230f423c

来源：{"manual_navigation_source": "docs/handoff/native-paired-performance-results-2026-10-01.md:3-11", "report": "docs/handoff/native-paired-performance-results-2026-10-01.md", "review_basis": "10-01 build2两轮四球短启动，显示计数与World发布率、真实长时体验区分。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:perf-862d

类型：尝试或候选，采用状态以status为准

目标：小规模项合并优化

做法：最多五项的tuple数组替代Dictionary，保持累加和排序

条件：云端874步ABBA，接触段Core；本地验证源SHA及语法

观察与结论：Core中位数14.813→13.833ms；尾延迟未一致改善

采用状态：本机源与补丁验证，App FPS待验

代码身份：base commit 7ba654ab62c1381ecbecaf1546fd544020fc9d74; source SHA 44dbcf764460f3ece266ebac5e9658cabf2995cee0e5f7d950e289dacbe1b04e→99e75427d69c065d55ce56b9cb854426c3789484b803b01dc444c828aa00aae5

来源：{"manual_navigation_source": "docs/handoff/2d-performance-862d-2026-11-01.md:3-7", "report": "docs/handoff/2d-performance-862d-2026-11-01.md", "review_basis": "11-01源hunk和云端874步结果；Core配对中位数非App FPS。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:window-input-1103

类型：尝试或候选，采用状态以status为准

目标：窗口输入表与物理运动接线

做法：Runtime发布raw窗口表并复用窗口插值，Dock AX pending时继续发布普通窗口

条件：两源消息补丁，基底47e0d4cc；云端方法与时序检查

观察与结论：本机零fuzz匹配补丁并应用；实际macOS输入和手感待验

采用状态：当时工作树未提交；当前启用状态未知

代码身份：Runtime SHA 67880434913ea290423d35e803d362030fdc71dca660fb9be7be1a8b66229665→7ba58d2019abcc83ca142446a72c43dce6ae02fca3da3e9278afbba39135a9d8

来源：{"manual_navigation_source": "docs/handoff/window-input-fix-2026-11-03.md:3-7", "report": "docs/handoff/window-input-fix-2026-11-03.md", "review_basis": "11-03未提交工作树接线；源哈希和云端检查支持阶段结论。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:window-hold-1103

类型：尝试或候选，采用状态以status为准

目标：窗口退避保持与指针合并

做法：安全区内保持直接退避，普通鼠标移动用有界邮箱合并

条件：三源消息补丁；云端420帧及15项队列方法

观察与结论：源重建哈希匹配；实际macOS输入和FPS待验

采用状态：当时工作树未提交；当前启用状态未知

代码身份：Runtime SHA 71a92183c84021c0688f35b71cafbc7fce58f70f6c1bdf9be9930d2e3e4ed5ac; World SHA 98ab24c02dc2f21402935e57d9e72fbf5521c8cb7e2b96829d7ba9b76d6b0856

来源：{"manual_navigation_source": "docs/handoff/window-hold-pointer-2026-11-03.md:3-7", "report": "docs/handoff/window-hold-pointer-2026-11-03.md", "review_basis": "11-03三源补丁及云端检查，真实Mac输入手感仍未验。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:window-light-sampling

类型：尝试或候选，采用状态以status为准

目标：窗口采色显示器坐标与归属

做法：同域AppKit显示器frame，显示器变更和销毁使旧请求失效

条件：云端编译夹具；本机语法解析

观察与结论：云端9项生产类及7项坐标夹具，本机真实副屏/GPU待验

采用状态：候选源码；可选采色非首版硬门

代码身份：base bfcb5cbd6a24d9da27ea6fbc19251a1ba8a9e986; patch SHA 97b351a42eee6deb92544692740bf61ec4d56881823f9ad9811d354a828157e9

来源：{"manual_navigation_source": "docs/handoff/window-sampling-2026-11-02.md:1-7", "report": "docs/handoff/window-sampling-2026-11-02.md", "review_basis": "11-02本机语法与云端便携测试；真实副屏、GPU及App待验。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:present-diagnostics

类型：诊断或来源审查

目标：每表面presentedTime诊断

做法：owned metrics可选计数，独立native allowlist

条件：默认关闭，不累加多个表面fps；云端便携夹具

观察与结论：本机语法解析；真实present样本待验

采用状态：诊断候选；默认关闭

代码身份：Runtime SHA 69117fa8f418fbd9cbb5abe2454a4ab4c764945a43fd625c01ea7e2646e6b665

来源：{"manual_navigation_source": "docs/handoff/window-sampling-2026-11-02.md:9-11", "report": "docs/handoff/window-sampling-2026-11-02.md", "review_basis": "11-02每表面presentedTime候选默认关闭，本机仅语法及SHA。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:render-tv

类型：尝试或候选，采用状态以status为准

目标：显示保真TV策略候选A

做法：CPU affine total variation预算2^-20调整至2^-19并追踪

条件：10-17原生离屏限定状态/外观矩阵

观察与结论：advance2旧预算拒绝而候选接受；共同接受态像素一致

采用状态：候选未合入，完整动态和用户视觉验收开放

代码身份：具体source identity见主题报告

来源：{"manual_navigation_source": "data/investigations/render-fidelity-policy-v2-native-20261017/README.md:1-13", "report": "data/investigations/render-fidelity-policy-v2-native-20261017/README.md", "review_basis": "10-17候选A有限离屏矩阵；无用户反馈声称，视觉验收开放。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:deflated-smooth

类型：诊断或来源审查

目标：放空运行时轮廓平滑诊断

做法：从真实世界稳定后放空，比较渲染前后轮廓角度及面积

条件：每形状240帧稳定＋480帧放空，种子7

观察与结论：treble转角符号交替0.6806→0.5694；预平滑面积减少4.51%

采用状态：诊断及后续约束建议；采用未知

代码身份：HEAD d58af7c51e7cc68ca6209c7d4f779d29d22da561

来源：{"manual_navigation_source": "data/investigations/deflated-render-smoothing/README.md:3-11", "report": "data/investigations/deflated-render-smoothing/README.md", "review_basis": "放空运行时折角与面积诊断，报告提出约束；未声明产品合入。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:donut-kink-test

类型：尝试或候选，采用状态以status为准

目标：donut平滑回归归因

做法：追查半径断言采样点与资产颈部改动

条件：9-18历史回归；donut放气轮廓

观察与结论：最远点在气嘴结口，资产颈长14.3→34.0mm；指定范围平滑算法无改动

采用状态：测试归因；后续处理需回查

代码身份：26a0db3

来源：{"manual_navigation_source": "data/investigations/rendermesh-kinks-regression/README.md:3-16", "report": "data/investigations/rendermesh-kinks-regression/README.md", "review_basis": "09-18测出断言受气嘴资产改变影响，限定所列历史提交区间。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:light-occlusion

类型：尝试或候选，采用状态以status为准

目标：窗口边光连续及前窗遮挡

做法：按前后顺序裁剪边段，并按距离分配光强；遮挡段限制深度

条件：重叠与内含窗口红绿场景

观察与结论：修复角落换边突变、前窗遮挡及每窗亮度；报告保留红绿数据

采用状态：历史报告记载修复及红绿；当前启用状态未知

代码身份：具体提交未知

来源：{"manual_navigation_source": "data/investigations/window-lighting-continuity/README.md:3-12", "report": "data/investigations/window-lighting-continuity/README.md", "review_basis": "窗光几何修复与红绿对照；报告未确定今天生产状态。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:edr-offscreen

类型：尝试或候选，采用状态以status为准

目标：EDR高光渲染侧与光照单位

做法：离屏MTLTexture预览与readback

条件：锁屏与显示器休眠；无nextDrawable及屏幕EDR能力读数

观察与结论：离屏preview可运行；真实显示器高亮范围未验证

采用状态：渲染侧历史尝试；用户视觉验收未知

代码身份：起点 e6749c7；实施HEAD 953f0c0

来源：{"manual_navigation_source": "data/investigations/edr-render-side/README.md:1-10", "report": "data/investigations/edr-render-side/README.md", "review_basis": "09-17锁屏离屏渲染通过，真实显示器EDR未验证。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:donut-1aa8

类型：尝试或候选，采用状态以status为准

目标：Donut dyadic组合r4

做法：Release构建后强制串行离屏观察、memo和UV检查

条件：36样本；16次推进World×四子步

观察与结论：已验证观察、memo及UV检查通过；无呈现FPS验收

采用状态：性能验收开放

代码身份：source SHA 1aa8e0cb216b7968b839ad1e88130667754a03aed6193e1542391813b9aea6ed

来源：{"manual_navigation_source": "data/investigations/donut-performance-1aa8-native/README.md:1-13", "report": "data/investigations/donut-performance-1aa8-native/README.md", "review_basis": "10-15本机一次Release和离屏观察，性能门明确开放。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所记阶段结论；当前状态按条目限制；自动字段定位仍作为检索线索。

### product:donut-afe9

类型：尝试或候选，采用状态以status为准

目标：Donut afe99发布消费验证

做法：继承memo、UV、publication检查并离屏观测

条件：512×512 BGRA8 四采样；36行；0 drawable

观察与结论：四项继承检查通过；性能验收开放

采用状态：独立候选观察；是否采用未知

代码身份：predecessor SHA 4ac83ede284defaa591bf7fbd94967772cf44cd4aa668ac58dcddc2314045147; source SHA afe99bbbca6a94183d9057a2051f22cb47d7311f952f9030d1d5e929bfa17315

来源：{"manual_navigation_source": "data/investigations/donut-performance-afe9-native/README.md:1-12", "report": "data/investigations/donut-performance-afe9-native/README.md", "review_basis": "独立来源与前驱，36行、0 drawable及四项检查；验收开放。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:normal-capture-r3

类型：尝试或候选，采用状态以status为准

目标：法线一致性及颈部高光离屏捕获

做法：double-accumulation chart-normal策略与原始四视图对照

条件：13个认证组件；256×256离屏；未上屏

观察与结论：1418组法线和7779顶点非normal位一致；人工观察颈部亮白条消失

采用状态：bounded capture；release HOLD、用户视觉验收开放

代码身份：source SHA 8fe123a0055ba21fe262797cb9b028a7773f4c1d7ae1a05e8968e027fcdf750c

来源：{"manual_navigation_source": "data/investigations/owned-renderer-visual-capture-native-r3/README.md:1-11", "report": "data/investigations/owned-renderer-visual-capture-native-r3/README.md", "review_basis": "四个离屏视图及法线位比较；人工观察亮条消失，用户视觉验收开放。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:neck-squeeze

类型：尝试或候选，采用状态以status为准

目标：颈结口挤压下膨胀

做法：限制标准帧颈根宽、结口后三边及各站横向宽度

条件：七形状三档挤压；离屏

观察与结论：结口宽增幅由321%至707%降至1.7%至9.2%

采用状态：历史实现报告；当前启用状态未知

代码身份：具体提交未知

来源：{"manual_navigation_source": "data/investigations/nozzle-knot-under-squeeze/README.md:1-15", "report": "data/investigations/nozzle-knot-under-squeeze/README.md", "review_basis": "七形状三档的结口宽度离屏测量；当前生产启用情况未知。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:shape-response-1103

类型：尝试或候选，采用状态以status为准

目标：形态响应与性能证据

做法：形态响应采用1.2.2子步速率，在保存退出点加入有界计时

条件：两源消息补丁；云端8个方法case

观察与结论：临时源输出哈希符合，实际交互及呈现FPS待验

采用状态：当时工作树未提交；当前启用未知

代码身份：Runtime SHA 65566f4f9d409fe7a7d375a793144acecd13c9ddd109859f2d7a7136dbbb86cd; SoftBalloon SHA 8d90be5d55a096359760217de0c6ef5740d5757e3fa556b7ba8f1f8b918b6251

来源：{"manual_navigation_source": "docs/handoff/shape-performance-2026-11-03.md:1-5", "report": "docs/handoff/shape-performance-2026-11-03.md", "review_basis": "消息补丁当时未提交，云端方法检查，本机实际操作和帧率待验。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:donut-4d15

类型：尝试或候选，采用状态以status为准

目标：Donut编码性能4d15

做法：UInt64.bigEndian单次append替换8次标量append

条件：512×512四采样，36请求与16次推进

观察与结论：观察/memo/UV/publication检查通过，0 drawable

采用状态：性能与发布验收开放

代码身份：base 56f7ed460528f03d467cfbb6a4fe17acf4c42370283fb351d8d7ba3ca0336ab3; source 4d15fefe39d81af58ac047bb0af68af06f4dc757e3335cad408b0c66e72bd71e

来源：{"manual_navigation_source": "data/investigations/donut-performance-4d15-native/README.md:1-9", "report": "data/investigations/donut-performance-4d15-native/README.md", "review_basis": "UInt64编码变化、36请求离屏和四检查；性能及release门开放。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:donut-4ac8

类型：尝试或候选，采用状态以status为准

目标：Donut组合r6

做法：两处实现叶及身份生成组成候选

条件：Release重建，36次离屏绘制与16次World推进

观察与结论：四项检查通过，0 drawable

采用状态：性能验收开放

代码身份：parent 4d15fefe39d81af58ac047bb0af68af06f4dc757e3335cad408b0c66e72bd71e; source 4ac83ede284defaa591bf7fbd94967772cf44cd4aa668ac58dcddc2314045147

来源：{"manual_navigation_source": "data/investigations/donut-performance-4ac8-native/README.md:1-9", "report": "data/investigations/donut-performance-4ac8-native/README.md", "review_basis": "r6两个实现叶，36离屏draw和四检查；0 drawable。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:donut-a9d3

类型：尝试或候选，采用状态以status为准

目标：Donut性能观察r1

做法：Round与Donut静止和推进离屏观察

条件：每种条件启动1次、稳定8次，共36行

观察与结论：Release构建及一次观察完成，0 drawable

采用状态：性能验收开放

代码身份：base 78e1aaf3e8df95d47716ac07eae0d408b6f7246f1a89ff906ddd70677ec1849f; source a9d33f30d8f396e91866bfcd32a9dee226f6baddfb14825fee367d75c50bef20

来源：{"manual_navigation_source": "data/investigations/donut-performance-a9d3-native/README.md:1-9", "report": "data/investigations/donut-performance-a9d3-native/README.md", "review_basis": "r1独立来源一次Release及36行离屏；性能门开放。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:donut-da76

类型：尝试或候选，采用状态以status为准

目标：Donut da76性能对照

做法：独立cache重建后运行离屏控制器

条件：36样本、16次World和64子步

观察与结论：Release构建及观察exit0；0 drawable

采用状态：一次离屏观察完成，性能验收未知，需核报告后续检查结果

代码身份：source da76fa135ab84e2c9bb1c8200083eac619afad6ee575868607fe0ae1027043d7

来源：{"manual_navigation_source": "data/investigations/donut-performance-da76-native/README.md:1-10", "report": "data/investigations/donut-performance-da76-native/README.md", "review_basis": "run03独立来源，Release及36样本/64子步；未呈现。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:donut-f381

类型：尝试或候选，采用状态以status为准

目标：Donut CPU组合证明复用

做法：校验封装组合闭包并Release构建离屏运行

条件：精确509文件、272规范化源文件及7个变化叶

观察与结论：闭包、构建和一次观察完成；指定检查器留开放门

采用状态：性能验收开放

代码身份：source f3811370a03db52dd0cb5585b55e6cf38dc08852e2d6f19ab016aef66e30b09d

来源：{"manual_navigation_source": "data/investigations/donut-performance-f381-native/README.md:1-7", "report": "data/investigations/donut-performance-f381-native/README.md", "review_basis": "CPU组合闭包比较与一次本机离屏；性能验收开放。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:renderer-component-r1

类型：尝试或候选，采用状态以status为准

目标：owned renderer组件原生构建及运行

做法：五个编译阶段和一个runtime尝试

条件：413个载体成员，独立监督与结束核验

观察与结论：编译五阶段通过；runtime SIGTRAP且无完成事务，原因未知

采用状态：运行状态未知，未重试

代码身份：Drive 1O3Ei1y5Xx9thE-Yy-bsQkDLdvxK

来源：{"manual_navigation_source": "data/investigations/owned-renderer-component-native-r1/README.md:1-7", "report": "data/investigations/owned-renderer-component-native-r1/README.md", "review_basis": "五个编译阶段通过，唯一runtime SIGTRAP，原因及GPU最终状态未知。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:visual-r1

类型：尝试或候选，采用状态以status为准

目标：组件视觉捕获r1

做法：使用13个固定库产品重链接App

条件：643文件固定目标

观察与结论：编译器三元表达式解析失败；未进入runtime

采用状态：历史失败；r2后继

代码身份：source identity见报告

来源：{"manual_navigation_source": "data/investigations/owned-renderer-visual-capture-native-r1/README.md:1-5", "report": "data/investigations/owned-renderer-visual-capture-native-r1/README.md", "review_basis": "组件载体就绪后App编译失败，未进入运行或GPU。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:visual-r2

类型：尝试或候选，采用状态以status为准

目标：组件视觉捕获r2

做法：验证700文件与源/工具链/资源门后调用App

条件：自动审批在创建进程前拒绝启动

观察与结论：无App进程与捕获；拒绝原因是当时构建禁令未撤销

采用状态：该阶段阻断；r3后继已取得捕获

代码身份：source identity见报告

来源：{"manual_navigation_source": "data/investigations/owned-renderer-visual-capture-native-r2/README.md:1-5", "report": "data/investigations/owned-renderer-visual-capture-native-r2/README.md", "review_basis": "自动审核在创建App进程前拒绝，无GPU及图像；是历史状态。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:mtoon

类型：组件或准备工作

目标：MToon10兼容资产

做法：保留可编辑折射源，VRoid/VRM以半透明色和轮廓高光兼容

条件：用户10-27同意折射非高优先

观察与结论：host测试；token exchange超时

采用状态：兼容路线，Unity执行未知

代码身份：Drive 1tPimeSF96lD44z8M9ZIDU5j9MJh31lL1

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3-10", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端人工回执记载MToon兼容、用户同意及host测试；原消息未独立读取。"}

待定位：["用户同意由云端回执转述，原始消息未独立读取。"]

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:round-direct-pressure

类型：尝试或候选，采用状态以status为准

目标：Round直接压力与固定气量

做法：20Pa薄壳加载至283Pa，再试固定气量卸载

条件：按历史回执的Round三维wall

观察与结论：197.734Pa最后记录无自交；283Pa厚壁自交

采用状态：该厚壁加载失败；固定气量非开口放气

代码身份：Drive 16i_r7meRc_E6nj_8HYfuGlfeKbFP5rPY; 1NOnFvEOuFF4Cla2qeWwtNjBI5PMxsZ_6

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:3-11", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端回执记录直接压力和固定气量实验；283Pa厚壁自交。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:round-quality

类型：尝试或候选，采用状态以status为准

目标：P参考与quality-shell

做法：P参考开口放气，trilinear/C1粗载体映射高分辨显示

条件：1696点载体映射139558显示点

观察与结论：五步2.623秒、115.75MiB；粗载体与fine能量等价未知

采用状态：用户选择由云端人工回执转述，原始消息待核；用户选P参考；真实完整放气仍需后续证据

代码身份：Drive 1mn2x35izeWr5E2FmMiYZq_ynpDFXmUjA; 1hSfplf4aORx6cQU2BO1tGqGCFwvzuH16

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:5-13", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "P参考和质量壳结果来自云端人工回执；用户选择原话未回源。"}

待定位：["用户决定在云端人工回执转述；原话需按回执来源核实。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:round-gent

类型：尝试或候选，采用状态以status为准

目标：Round Gent材料与参考后继

做法：改变材料与制造参考继续N/MAX及卸载

条件：历史回执有限加载

观察与结论：N15.2744L、MAX43.0048L及425×516mm；与艺术424×649有差异

采用状态：卸载14 accepted后颈肩接触缺口停止该实验

代码身份：Drive 1uJ6j8y0Tpd92G2HTYrfhCUhjcXS94uQJ；1zyPZTuUf53ROAgBdIHdh3KNff1peYDuu；1VNnzwZNj7Wh8ne3x1z5t17XC3O3B2wds

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:13-13", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "N/MAX体积及三项Drive ID逐字核对；结论由人工回执转述。"}

核查范围：Drive ID逐字与回执第13行核对；报告转述；自动字段定位仍作为检索线索。

### product:3d-thickness

类型：尝试或候选，采用状态以status为准

目标：法线厚度和shader桥

做法：h0/J法线厚度与物理伸长场绑定显示

条件：N态数据和端点检查

观察与结论：物理wall漂移+0.043%，display -0.328%；嘴部与z≤7mm失效区保留

采用状态：端点有限证据；全路径和标定待核

代码身份：Drive 13pCnIDkWKlD-TXoP4ZzyjuU1n4w7dALw

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:17-21", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端回执记录h0/J端点漂移与失效区；不是全路径。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:donut-midwall

类型：尝试或候选，采用状态以status为准

目标：Donut中面细分显示

做法：由高精度逐点搬运改为中面细分显示

条件：630526点双wall amount2，8静态slab

观察与结论：旧肩颈映射真实自交；新静态显示比较获批

采用状态：云端回执称该静态显示比较获批；原始用户消息及全路径待核

代码身份：Drive 11r5iUTEV309xy9Qw1uXS65Sj_DgVU6UQ; 1-qwualz-ymccuYTNd9h51XPdp4yG3ClN

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:18-22", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "云端回执记录逐点旧映射自交、630526点新显示8静态slab；获批为回执转述。"}

待定位：["用户获批记录目前为人工回执转述。"]

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:donut-gent64

类型：尝试或候选，采用状态以status为准

目标：Donut Gent大态与实际64 Normal

做法：以finite Gent探索至256，后选actual64 Normal

条件：历史256及用户后续选择

观察与结论：256为6.9539L、355.83×284.44mm，艺术355.31×320.35mm

采用状态：用户选择由云端人工回执转述，原始消息待核；用户选actual64；256转历史大态

代码身份：Drive 1wEFSQY9R_U1MuZMC4dOiWnldbfvrRYlj; 1WheYhKsMxnlKElBO5tBDbMQJjqQyVTH-

来源：{"manual_navigation_source": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md:19-22", "report": "docs/reviews/external-audit-20261114/CLOUD-ASSET-LINEAGE-20261020-29.md", "review_basis": "finite Gent256及用户选actual64为云端人工回执转述，原话待核。"}

待定位：["用户决定在云端人工回执转述；原话需按回执来源核实。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:hidden-metal

类型：尝试或候选，采用状态以status为准

目标：隐藏Metal性能尝试

做法：启动已签名候选并拟采9秒离屏

条件：2026-11-04三次直接启动

观察与结论：均未到native-ready；前两次目录合同拒绝，第三次信号6原因未知

采用状态：无性能结果

代码身份：App SHA 59c3f2984606a6ffb26e9a615bb17f4fa279f50d02bd848675d9cf0c087cda2a

来源：{"manual_navigation_source": "data/investigations/2d-offscreen-metal-20261104/README.md:1-14", "report": "data/investigations/2d-offscreen-metal-20261104/README.md", "review_basis": "三次启动均未ready；目录拒绝两次和第三次信号原因未知。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:window-edge-anchor

类型：尝试或候选，采用状态以status为准

目标：窗口固定边和比例锚点

做法：固定edge及t并贯穿命令、求解、持久化；旧档保留旧偏移

条件：2026-10-01实现阶段，15项专属测试已写

观察与结论：提供四边及输入校验；当时未编译运行

采用状态：历史实现阶段，后续需核验

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/d1-window-edge-product-2026-10-01/README.md:1-15", "report": "data/investigations/d1-window-edge-product-2026-10-01/README.md", "review_basis": "10-01生产实现与测试已写，当时未编译或运行；后续不可由此推知。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:frame-cap

类型：尝试或候选，采用状态以status为准

目标：退避状态的单帧位移限制

做法：帧末限定质心位移

条件：2026-09-17；退避限速窗口及回普通层0.35秒

观察与结论：默认0.040米/帧；范围为特定退避阶段

采用状态：历史实现，当前启用未知

代码身份：baseline 147b7a1

来源：{"manual_navigation_source": "data/investigations/decision-181-frame-displacement-cap/README.md:1-15", "report": "data/investigations/decision-181-frame-displacement-cap/README.md", "review_basis": "09-17限速适用退避及返回普通层0.35秒，非全局；当前状态未知。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:dock-0930

类型：尝试或候选，采用状态以status为准

目标：自动隐藏Dock保护原型

做法：CG窗口矩形加后台AXList候选，输入保护独立物理开关

条件：2026-09-30；锁屏probe无法取得屏幕

观察与结论：旧CG策略部分门通过；新AX sampler当时未编译且实机待验

采用状态：历史候选；后续R27/R28

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/dock-2026-09-30/README.md:1-15", "report": "data/investigations/dock-2026-09-30/README.md", "review_basis": "AX采样候选和旧CG路径；旧文中真实Dock验证尚待。"}

核查范围：goal、method、observation、status按报告上下文核对；历史阶段报告支持；当前状态未外推；自动字段定位仍作为检索线索。

### product:donut-e5af

类型：尝试或候选，采用状态以status为准

目标：Donut纹理绘制及普通光栅后继

做法：先按原生绘制seam再修recipe执行普通光栅

条件：run-02及run-06同主题独立尝试

观察与结论：run-02在纹理draw seam拒绝；run-06离屏Metal draw通过，云端复核待

采用状态：run-02拒绝；run-06在不同源码组合下native PASS，报告时独立云端postcheck待完成

代码身份：run-02 source e5af649e27b9c8002e37e50d45ca1383c277075f62684f68881014d817cc368c；run-06 base 69a632411496ea9dbf245d3925af4045819b6c65b85da22da3fcc683d1c55406 + five-leaf overlay，source 8d9fbf7bd310b47f5f54383291390e05846b20a653ee52e449da24056ee240be，binary b296fe13d5cba7fea09293f891911bcce2d08312274e32c3c87818d56ccb5c61

来源：{"manual_navigation_source": "data/investigations/donut-app-metal-offscreen-e5af649e/README.md:1-20", "report": "data/investigations/donut-app-metal-offscreen-e5af649e/README.md", "review_basis": "run-02与run-06不是相同源码：run-06为69a632基底加五叶overlay，8d9f候选；各自结果及时点状态分别记录。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:donut-1f1

类型：尝试或候选，采用状态以status为准

目标：Donut provider图遍历优化

做法：精确邻居过滤取代减去增长visited集

条件：Release和36次512×512离屏绘制

观察与结论：四检查通过；推进case 8/8超16.67ms诊断间隔，0 drawable

采用状态：性能验收开放

代码身份：source 1f1fec8c3d85596a33bb94b5e01c325d9f51177ec618b03bc2a78d4bd7e13e6c

来源：{"manual_navigation_source": "data/investigations/donut-performance-1f1-native/README.md:1-18", "report": "data/investigations/donut-performance-1f1-native/README.md", "review_basis": "provider图遍历变化、36离屏与四检查；性能门开放。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:donut-56f7

类型：尝试或候选，采用状态以status为准

目标：Donut 56f7组合候选

做法：固定来源组合及有限离屏观察

条件：36 draw、16 World、每次四子步

观察与结论：三检查通过；无呈现drawable

采用状态：性能验收开放

代码身份：1aa8e0cb216b7968b839ad1e88130667754a03aed6193e1542391813b9aea6ed→56f7ed460528f03d467cfbb6a4fe17acf4c42370283fb351d8d7ba3ca0336ab3

来源：{"manual_navigation_source": "data/investigations/donut-performance-56f7-native/README.md:1-19", "report": "data/investigations/donut-performance-56f7-native/README.md", "review_basis": "独立源码身份、36次绘制及三检查，性能门开放。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:edr-feedback

类型：诊断或来源审查

目标：EDR默认亮度与高光反馈

做法：先核用户反馈与生产色彩空间及元数据

条件：2026-10-01，两台不同屏幕Mac

观察与结论：用户反馈整体变暗且高光未超paper white；因素未分别实测

采用状态：低优先待研究

代码身份：Swift baseline cd3feda；主线714bf8d

来源：{"manual_navigation_source": "data/investigations/edr-highlights-2026-10-01/README.md:1-11", "report": "data/investigations/edr-highlights-2026-10-01/README.md", "review_basis": "10-01用户现场反馈由报告转述，根因占比未实测。"}

待定位：["用户实屏反馈由历史报告转述，原始用户记录待核；亮度变化原因未实测。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:liquid-colour-fix

类型：尝试或候选，采用状态以status为准

目标：1.2.1水色遮盖与闪烁

做法：驻波陡度限制抑制波长退化闪烁，按水深透射保留球皮色；第二轮按视觉厚度吸收

条件：build15用户反馈，生产离屏入口与冻结round快照

观察与结论：真实快照中低波长振幅逐帧反号；两轮着色器红绿对照完成，二轮用户观感待确认

采用状态：1.2.2 build16合入；二轮用户观感当时待确认

代码身份：baseline e58e28d；31e11ab→d1fadfa→49fcdc7

来源：{"manual_navigation_source": "data/investigations/liquid-surface-render-fix/README.md:13-64", "report": "data/investigations/liquid-surface-render-fix/README.md", "review_basis": "驻波闪烁及色彩第一轮；第二轮与用户观感见同报告102-125行。"}

待定位：["原始用户观感反馈仍需查阅报告指向的现场资料；第二轮最终视觉确认当时未完成。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:liquid-chamber-mask

类型：尝试或候选，采用状态以status为准

目标：IF-10多腔液面渲染

做法：在UV上生成512×512离散腔掩码并最近采样

条件：旧七形状donut六腔，其余单腔

观察与结论：生产离屏入口绿测，孔及兔喉干区未染色

采用状态：静态受控绘制证据，动态体验待验

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/liquid-surface-rendering/README.md:1-14", "report": "data/investigations/liquid-surface-rendering/README.md", "review_basis": "IF-10多腔R8掩码与生产离屏检查；仅静帧。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:blur-prototype

类型：尝试或候选，采用状态以status为准

目标：背景模糊真实视觉原型

做法：NSVisualEffectView背窗与CALayer backgroundFilters对比

条件：2026-10-01用户实屏；排除屏幕捕获

观察与结论：系统材质模糊带tint；CALayer配置透明无可见模糊

采用状态：当前原型未接入；后续公开方案见复核

代码身份：v3已运行；radius-control-v4独立编译

来源：{"manual_navigation_source": "data/investigations/live-balloon-background-blur-2026-10-01/README.md:1-13", "report": "data/investigations/live-balloon-background-blur-2026-10-01/README.md", "review_basis": "10-01用户实屏反馈由本地报告转述；系统材质有tint，CALayer原型无可见模糊。"}

待定位：["实屏反馈为报告转述；原始用户记录尚未读取。"]

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:metal-macos14

类型：组件或准备工作

目标：Metal安全浮点API兼容

做法：核对fastMathEnabled及macOS15新mathMode映射

条件：2026-10-15 SDK文档与类型检查

观察与结论：旧开关文档对应safe和precise；真实macOS14 FTZ运行未知

采用状态：研究，renderer运行门未解除

代码身份：NC7NormalChartRuntime / Shader；源码身份见报告

来源：{"manual_navigation_source": "data/investigations/metal-math-macos14-20261015/README.md:1-15", "report": "data/investigations/metal-math-macos14-20261015/README.md", "review_basis": "10-15公开API和SDK兼容研究；macOS14实际FTZ运行未知。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:render-122

类型：诊断或来源审查

目标：1.2.2渲染来源与固定网格

做法：按BuildInfo核对Git源与历史快照、阅读渲染路径

条件：2026-10-18，App build16

观察与结论：80跟踪文件与提交匹配；固定索引和UV、Metal普通光栅路径

采用状态：作为声明源码基线；二进制逐位重建未知

代码身份：commit d9075a688d43ab5ba6e7992a0513fe8756ee8e26

来源：{"manual_navigation_source": "data/investigations/native-122-render-provenance-20261018/README.md:3-20", "report": "data/investigations/native-122-render-provenance-20261018/README.md", "review_basis": "10-18 BuildInfo与d9075a6快照核对；版本来源可信，二进制重建未证明。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:neck-contact-measure

类型：尝试或候选，采用状态以status为准

目标：窗口与球间颈根测量

做法：沿接触路径测颈根，区分鼠标手势

条件：2026-09-17，纯PhysicsWorld离屏

观察与结论：接触路径主扫描颈部运动由力学带动，气压通道所需变化0.09%至3.74%，实测38%至86%

采用状态：诊断；具体结果待查报告

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/neck-contact-path/README.md:1-9", "report": "data/investigations/neck-contact-path/README.md", "review_basis": "09-17接触路径测量，报告284-295行记录力学带动。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:neck-contact-fix

类型：尝试或候选，采用状态以status为准

目标：接触颈根过伸修复

做法：修改SoftBalloon与ContactSolver并加专项测试

条件：2026-09-17，从干净HEAD归档加专属源码编译

观察与结论：报告记载七形状窗口/接触候选及测试；Notes撤走后λ仍5.81，高于4.5目标

采用状态：离屏修复，当前启用未知

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/neck-root-contact-fix/README.md:64-105", "report": "data/investigations/neck-root-contact-fix/README.md", "review_basis": "候选对照及采用修法；报告136、254行保留Notes残余超门。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:notes-neck-assets

类型：尝试或候选，采用状态以status为准

目标：Notes定稿颈链和SSF资产

做法：当前轮廓重新生成边界、网格、Delta与sidecar

条件：2026-10-01；静态认证，无生产修改

观察与结论：三套资产认证，最小静态通过候选601粒子933三角

采用状态：静态候选；物理及采用未知

代码身份：baseline资产178粒子258三角，SHA见manifest

来源：{"manual_navigation_source": "data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md:1-9", "report": "data/investigations/notes-current-asset-neck-ssf-plan-2026-10-01/README.md", "review_basis": "三套Notes资产静态认证，最小601粒子候选，无物理验证。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-config

类型：尝试或候选，采用状态以status为准

目标：图案配置及持久化

做法：OverlaySlot、选择、出生命令和快照存档传播

条件：批次4；多任务重负载

观察与结论：Core部分22项及存档恢复测试通过；会话结束时完整套件仍在运行

采用状态：历史实现阶段，当前启用未知

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/pattern-batch-4/README.md:1-8", "report": "data/investigations/pattern-batch-4/README.md", "review_basis": "模型、命令、存档；报告43、47和101行区分实际通过与后台尚未完成。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-ui

类型：尝试或候选，采用状态以status为准

目标：图案设置与运行时接线

做法：接设置界面及批次1至4运行时

条件：批次5；机器锁屏，无窗口

观察与结论：相关代码编译通过；版式未截屏确认

采用状态：历史接线；验收待后继

代码身份：baseline 9ea0bd51904d64a96c277055487912514754740d

来源：{"manual_navigation_source": "data/investigations/pattern-batch-5/README.md:1-16", "report": "data/investigations/pattern-batch-5/README.md", "review_basis": "锁屏仅编译及模型测试，未确认设置界面外观。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-menu

类型：尝试或候选，采用状态以status为准

目标：图案菜单及动态decor

做法：新增setDecor命令以传播已出生气球配置

条件：批次6；锁屏，仅编译与菜单行为检查

观察与结论：菜单和收尾按行为测试验证，完整用户视觉未知

采用状态：历史阶段

代码身份：baseline 222db87

来源：{"manual_navigation_source": "data/investigations/pattern-batch-6/README.md:1-10", "report": "data/investigations/pattern-batch-6/README.md", "review_basis": "IF-8和菜单；报告66-87行为实测套件。"}

待定位：["用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-drag-withdrawn

类型：尝试或候选，采用状态以status为准

目标：图案画布拖动候选

做法：尝试恢复定位拖动

条件：2026-10-01；决策218已撤销画布拖动

观察与结论：需求复核后撤回候选，未编译

采用状态：明确不采用；保留原决策

代码身份：baseline 5621d86ab84daa4de6357b1df440e40b59c2c19a

来源：{"manual_navigation_source": "data/investigations/pattern-canvas-drag-2026-10-01/README.md:1-10", "report": "data/investigations/pattern-canvas-drag-2026-10-01/README.md", "review_basis": "决策218替代旧设计，候选撤回且未编译。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-opacity-test

类型：诊断或来源审查

目标：画布透明度测试判据修复

做法：改用适当像素判定区分透明度

条件：2026-09-18深色画布离屏

观察与结论：alpha0.35红通道0.485高于旧0.45阈值，导致两种像素计数相同

采用状态：测试判据问题；当前采用状态未知

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/pattern-canvas-opacity-red/README.md:1-16", "report": "data/investigations/pattern-canvas-opacity-red/README.md", "review_basis": "深色背景下固定阈值解释计数不变；测试判断错误。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-preview

类型：尝试或候选，采用状态以status为准

目标：自定义颜色和真实图案预览

做法：后台60ms节流并接真实BalloonRenderer预览

条件：2026-10-01调查与接线

观察与结论：自定义预览色接线后像素红绿及11项画布测试通过；RGB监听未做真实宿主窗口验证

采用状态：历史修复，具体验收详见报告

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/pattern-preview-integration/README.md:37-43", "report": "data/investigations/pattern-preview-integration/README.md", "review_basis": "实际添加自定义预览色及像素红绿；监听未做真实宿主验证。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持所述历史阶段；用户原话另按证据缺口标注；自动字段定位仍作为检索线索。

### product:pattern-layout

类型：尝试或候选，采用状态以status为准

目标：图案页签六项布局

做法：修复预览轮廓、库行溢出及属性栏等

条件：2026-09-18；NSView位图和SwiftUI fittingSize离屏

观察与结论：以离屏方式验证修复；真实窗口验收未知

采用状态：历史候选，后续第二轮

代码身份：worktree-agent-a0edadd2142083ef5

来源：{"manual_navigation_source": "data/investigations/pattern-settings-ui-fixes/README.md:1-17", "report": "data/investigations/pattern-settings-ui-fixes/README.md", "review_basis": "09-18离屏布局修复，真实App视觉状态未知。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:pattern-ui2

类型：尝试或候选，采用状态以status为准

目标：图案页签第二轮与原生菜单

做法：调整图案页签与菜单栏和原生菜单

条件：2026-09-18夜，允许真实屏幕及截图

观察与结论：七项图案页问题单列，详见报告

采用状态：历史阶段；逐项结果待查

代码身份：worktree-agent-a7ec9ee6ef12c4e84

来源：{"manual_navigation_source": "data/investigations/pattern-ui-round-2/README.md:17-27", "report": "data/investigations/pattern-ui-round-2/README.md", "review_basis": "09-18七项症状及修复表，逐项报告包含截图与判据。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:present-handler

类型：诊断或来源审查

目标：drawable呈现节奏诊断

做法：addPresentedHandler读取presentedTime，区分渲染回调与呈现

条件：2026-10-01默认诊断候选，2.1 build2

观察与结论：Release回归通过；其后ABBA原生观察

采用状态：历史接入，输出每表面呈现节奏

代码身份：build2，源码身份见报告

来源：{"manual_navigation_source": "data/investigations/presentation-cadence-2026-10-01/README.md:1-12", "report": "data/investigations/presentation-cadence-2026-10-01/README.md", "review_basis": "先前候选后经Root应用与Release回归；实际呈现率后续ABBA。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:svg-store

类型：尝试或候选，采用状态以status为准

目标：自定义形状资料与版本存储

做法：新增模型/Store和修订冲突检查

条件：2026-10-01 Release验证

观察与结论：13项存储测试通过；不调用生成和物理

采用状态：生产存储基础，动态注册另待后续

代码身份：59df691dd523

来源：{"manual_navigation_source": "data/investigations/svg-import-foundation-2026-10-01/README.md:1-8", "report": "data/investigations/svg-import-foundation-2026-10-01/README.md", "review_basis": "自定义资料与Store Release构建及13测试，未运行生成或物理。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:svg-direction

类型：尝试或候选，采用状态以status为准

目标：SVG预览手选方向延伸

做法：方向终点允许超frame，基点和区域仍拒绝留白

条件：2026-10-01 v4集成

观察与结论：40项回归及两轮独立原生输入检查通过

采用状态：预览输入通过；生成认证另算

代码身份：e5567a692fd2

来源：{"manual_navigation_source": "data/investigations/svg-import-preview-2026-10-01/README.md:1-9", "report": "data/investigations/svg-import-preview-2026-10-01/README.md", "review_basis": "10-01 v4方向终点可越frame；40项回归与两轮原生输入检查。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-shared-reader

类型：尝试或候选，采用状态以status为准

目标：SVG轮廓解析器共享

做法：将原balloonc解析逻辑复用于预览

条件：2026-10-01 Release及Reader测试

观察与结论：15项通过，9份冻结轮廓Double逐位一致

采用状态：共享Reader实现，支持子集按原文

代码身份：a6f74063a21f

来源：{"manual_navigation_source": "data/investigations/svg-parser-sharing-2026-10-01/README.md:1-7", "report": "data/investigations/svg-parser-sharing-2026-10-01/README.md", "review_basis": "10-01 15项Reader与九个轮廓逐位一致；集成38项。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:thermal-input

类型：尝试或候选，采用状态以status为准

目标：节能温度阈值输入

做法：温度值替代热压力档位，使用私有传感器接口

条件：2026-09-18锁屏，仅模型与编译

观察与结论：设置界面排版和手感未实测

采用状态：历史实现；当前启用状态待核

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/thermal-temperature-input/README.md:1-10", "report": "data/investigations/thermal-temperature-input/README.md", "review_basis": "温度数值阈值依赖私有接口；锁屏未观察布局。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:moving-window-contact

类型：诊断或来源审查

目标：移动窗口挤压尖点调查

做法：区分真实目标y与可行seed z并追踪窗口流

条件：2026-09-30 2.0 build3用户反馈

观察与结论：生产路径双方均使用边界积分接触；局部seed疑点尚未证因

采用状态：只读调查

代码身份：baseline 955608d6356656a406f73a9c2e8a39c7d924ce54

来源：{"manual_navigation_source": "data/investigations/window-contact-2026-09-30/README.md:1-12", "report": "data/investigations/window-contact-2026-09-30/README.md", "review_basis": "用户反馈来自报告；seed初始形态只是假设，不能认定根因。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:window-restore

类型：尝试或候选，采用状态以status为准

目标：恢复及有限窗口约束

做法：清临时抓取并保共同平移，对相对形变做CCD和有限axis cell

条件：2026-11-02云端有限轨迹，本机四源fuzz0及语法

观察与结论：云端静窗支撑约23秒移除后落地；本机App未构建

采用状态：有限候选，本机输入及FPS待验

代码身份：base 47e0d4cc8db32ddbe6e64242a861f3bc0ae1cd68; patch SHA 40952917224276ec0cb030d6474bb63ba56b624e791244fe833685f0f5a33d24

来源：{"manual_navigation_source": "docs/handoff/2d-restore-window-v3-2026-11-02.md:1-7", "report": "docs/handoff/2d-restore-window-v3-2026-11-02.md", "review_basis": "11-02四源补丁与云端有限场景，本机仅源与语法确认。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:water-round2

类型：尝试或候选，采用状态以status为准

目标：水色与水线视觉二轮

做法：水下按球皮厚度吸收，移除水线亮带

条件：2026-09-19用户补充，后2026-09-20过渡带定为2mm

观察与结论：五个提交合main并出1.2.2 build16；二轮观感待用户最终确认

采用状态：历史合入，用户视觉待确认

代码身份：e58e28d→31e11ab→d1fadfa→49fcdc7

来源：{"manual_navigation_source": "docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md:3-13", "report": "docs/handoff/claude-opus-water-rendering-progress-2026-09-19.md", "review_basis": "用户反馈与修改报告，1.2.2 build16合入，第二轮观感待确认。"}

待定位：["用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:rope-reconnect

类型：尝试或候选，采用状态以status为准

目标：窗口绳端原子重连

做法：连接后端、AppDelegate回调和真实场景身份队列

条件：2026-10-01 2.1 build19

观察与结论：466通过、1单屏跳过；新增后端UI及队列通过

采用状态：历史已集成，真实鼠标体验待验

代码身份：baseline 5621d86；提交 ad36f0151e

来源：{"manual_navigation_source": "docs/handoff/rope-nonperformance-followup-2026-10-01.md:1-9", "report": "docs/handoff/rope-nonperformance-followup-2026-10-01.md", "review_basis": "10-01 build19原子重连已集成与466项回归，鼠标及中段物理未完成。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:pattern-gui

类型：尝试或候选，采用状态以status为准

目标：图案选择器原生GUI修正

做法：横排选择器替换原生菜单避免裁切

条件：2026-10-01有界GUI组件

观察与结论：指定、随机及保存重开等观察通过

采用状态：build20已构建；整App材质体验待验

代码身份：build20 source 59f7b8f

来源：{"manual_navigation_source": "docs/handoff/pattern-and-background-blur-followup-2026-10-01.md:1-5", "report": "docs/handoff/pattern-and-background-blur-followup-2026-10-01.md", "review_basis": "10-01受控组件GUI核对及build20，完整产品体验未验。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:stretch-opacity

类型：尝试或候选，采用状态以status为准

目标：拉伸与球皮透明度

做法：Metal按局部λ推厚度1/λ²并映射alpha

条件：2026-10-01代码盘点

观察与结论：实现存在；round、treble和notes实际观感待用户核对

采用状态：生产实现记录，视觉验收开放

代码身份：source identity见来源清单

来源：{"manual_navigation_source": "docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md:1-12", "report": "docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md", "review_basis": "10-01代码盘点有1/λ²实现，真实视觉验收记录未找到。"}

待定位：["用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:svg-cut

类型：尝试或候选，采用状态以status为准

目标：SVG颈横切口

做法：严格两交点切cap并保原主体、孔与来源索引；v2改为det+1框架

条件：2026-10-01 米制输入，范围4096顶点

观察与结论：cutPrepared；明确拒绝复杂不合法几何，颈生成尚未执行

采用状态：几何组件；非动态注册

代码身份：base 084f36bf6c528f1c9f71ec9dce808d293faf30bc; commit 262577eaf0e7a3e762e20d182bc61cf3488749ba

来源：{"manual_navigation_source": "docs/handoff/svg-neck-cut-geometry-2026-10-01.md:1-13", "report": "docs/handoff/svg-neck-cut-geometry-2026-10-01.md", "review_basis": "10-01 cutPrepared几何与det+1局部坐标；未生成或注册。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-standard-boundary

类型：尝试或候选，采用状态以status为准

目标：标准颈接合已验证

做法：44点定稿轮廓与真实切口连接，单调Hermite腰

条件：2026-10-01 14新测试；2.1历史参考口径

观察与结论：62项真实XCTest通过；输出离散边界

采用状态：standardBoundaryPrepared；未接产品物理

代码身份：base 07b68f7365a21155ff9acc07d1cc747baffa8bd6; ref SHA 719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3

来源：{"manual_navigation_source": "docs/handoff/svg-standard-neck-boundary-2026-10-01.md:1-15", "report": "docs/handoff/svg-standard-neck-boundary-2026-10-01.md", "review_basis": "10-01 44点参考、62项检查及工程Hermite腰；未接产品物理。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-standard-mesh

类型：尝试或候选，采用状态以status为准

目标：标准内部网格构造

做法：保留44个颈点及原始对应，约束网格与MVC重构

条件：2026-10-01显式区域合同

观察与结论：74项测试通过，状态standardMeshPrepared

采用状态：组件未重包；完整认证待后续

代码身份：base 5cd6526f3c6ebf2a5c3d6c4e4a028e88f60c6192

来源：{"manual_navigation_source": "docs/handoff/svg-standard-mesh-preparation-2026-10-01.md:1-9", "report": "docs/handoff/svg-standard-mesh-preparation-2026-10-01.md", "review_basis": "10-01受限网格构建、74项检查，standardMeshPrepared。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:svg-ssf-port

类型：尝试或候选，采用状态以status为准

目标：标准网格三态生成移植

做法：纯bytes接标准语义网格输出D/MAX/Delta及sidecar

条件：2026-10-01，同输入旧函数对照

观察与结论：输出逐字节相同，35进程案例通过；无孔回归

采用状态：generatedUncertified

代码身份：base 262577eaf0e7a3e762e20d182bc61cf3488749ba; commit 1a9aa8e80407

来源：{"manual_navigation_source": "docs/handoff/svg-standard-ssf-port-2026-10-01.md:1-13", "report": "docs/handoff/svg-standard-ssf-port-2026-10-01.md", "review_basis": "10-01同输入逐字节及35进程案例，generatedUncertified且无孔回归。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:pressure-neck-causal

类型：尝试或候选，采用状态以status为准

目标：颈部压力因果原型

做法：冻结normal材料参考，只改共享腔目标面积

条件：2026-09-23 独立data实验

观察与结论：本文为实验设计及背景；本条未核具体实验结果

采用状态：设计及实验阶段，非产品验收

代码身份：source identity未知

来源：{"manual_navigation_source": "docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md:1-13", "report": "docs/handoff/v2-pressure-neck-causal-prototype-2026-09-23.md", "review_basis": "09-23设计和独立实验计划；此摘要未给结果，观察明确待查。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:round-neck-v1

类型：尝试或候选，采用状态以status为准

目标：Round九个颈部候选

做法：肩过渡带和乘性横向律构造三种球身乘三档颈长

条件：2026-09-25静态作者几何

观察与结论：九个三态资产C1-C12及五条红控；用户选型另查

采用状态：提交说明记载九资产静态门；原实验报告待核

代码身份：commit 1c2b3dc5ef25

来源：{"manual_navigation_source": "/tmp/balloon-history-review/commits.jsonl:None-None", "report": "/tmp/balloon-history-review/commits.jsonl", "review_basis": "只读提交subject与变更路径，尚未核源码diff或原始报告；用户接受与结果按待核。"}

待定位：["提交标题支持阶段线索；原始实验报告及源码diff尚待逐项核对。", "用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。"]

核查范围：提交元数据与路径样本审阅；线索，非实现验收；自动字段定位仍作为检索线索。

### product:round-neck-v2

类型：尝试或候选，采用状态以status为准

目标：Round圆柱颈与圆滑收口v2

做法：沿弧长映射flare、逐顶点运动和严格伸长检查

条件：2026-09-25九条红控及C1-C12

观察与结论：静态门通过，用户后续目检未通过

采用状态：提交说明记载静态门及后续用户反馈；原报告和用户消息待核

代码身份：5c2a834c051b→d1245f5f2615；用户反馈cd44a7de3091

来源：{"manual_navigation_source": "/tmp/balloon-history-review/commits.jsonl:None-None", "report": "/tmp/balloon-history-review/commits.jsonl", "review_basis": "只读提交subject与变更路径，尚未核源码diff或原始报告；用户接受与结果按待核。"}

待定位：["提交标题支持阶段线索；原始实验报告及源码diff尚待逐项核对。", "用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。"]

核查范围：提交元数据与路径样本审阅；线索，非实现验收；自动字段定位仍作为检索线索。

### product:round-neck-v3

类型：尝试或候选，采用状态以status为准

目标：Round颈部动态前沿v3至v3.2

做法：v3前沿、v3.1逐行剖面、v3.2平滑过渡和c-ii软档

条件：2026-09-25证据与用户目检

观察与结论：v3作者几何和运动学证据保全；v3.2及用户目检结果来自提交说明，原始v3.2资料待核

采用状态：v3.2用户目检通过为提交说明记录，原始用户记录待核

代码身份：7e55b649bb66→ef8b1d9413b2→a7003f46e457；用户决定395859ffc291

来源：{"manual_navigation_source": "data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md:1-5", "report": "data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/README.md", "review_basis": "保全原文为v3，不可作为v3.2红控与用户接受的直接证据。"}

待定位：["当前保全文件为v3，v3.2和用户目检须回读对应原始文件。"]

核查范围：核查v3正文与v3.2提交摘要来源区别；v3正文已读；v3.2及原用户反馈待核；自动字段定位仍作为检索线索。

### product:window-light-scheduling

类型：尝试或候选，采用状态以status为准

目标：窗口采色CPU调度优化

做法：避免慢异步采样重叠，缓存内容并对失败指数退避

条件：2026-09-18替身睡眠113ms；前次截图往返测量113/119/403ms

观察与结论：调度测试实测；WindowServer CPU改善为推算

采用状态：历史候选，实际机器CPU复测待核

代码身份：source identity未知

来源：{"manual_navigation_source": "data/investigations/lighting-cpu-hang/README.md:12-62", "report": "data/investigations/lighting-cpu-hang/README.md", "review_basis": "替身调度测试实测，WindowServer CPU为推算；先前截图耗时未重测。"}

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### product:world-comparator-122

类型：尝试或候选，采用状态以status为准

目标：1.2.2与7956 World性能比较

做法：恢复未改d9075a6 Core及发布Donut资产，按1/3/5球AB/BA

条件：2026-10-17；1/3/5球AB/BA输入级比较，几何、气量、求解及chart输出不同

观察与结论：World调用中位0.695/1.929/3.334ms对46.360/139.757/233.249ms

采用状态：同场景有限对照，App FPS和算法单因子未知

代码身份：d9075a688d43ab5ba6e7992a0513fe8756ee8e26；candidate SHA 795601efdc8114daef90bcaef1a23c8ba69ef90c59e664f05dacbc33e4bea51d

来源：{"manual_navigation_source": "data/investigations/native-performance-baseline-20261017/README.md:82-88", "report": "data/investigations/native-performance-baseline-20261017/README.md", "review_basis": "10-17异输入as-shipped World对照，1/3/5球中位数；非算法单因素及App帧率。"}

核查范围：目标、做法、观察和阶段状态按来源上下文核对；报告记录及其限定范围；用户原话与产品验收不自动继承；自动字段定位仍作为检索线索。

### product:round-deflated-ellipse

类型：尝试或候选，采用状态以status为准

目标：round放气轮廓椭圆化

做法：按round单形状调整放气关键帧及资产生成

条件：2026-09-17/18逐形状资产审查

观察与结论：原报告有几何对照及一个静默失效问题；具体观感为代理判断

采用状态：历史资产候选，用户观感采用需回查

代码身份：baseline ba19a18

来源：{"manual_navigation_source": "data/investigations/shape-assets-neck-nozzle/README.md:85-135", "report": "data/investigations/shape-assets-neck-nozzle/README.md", "review_basis": "round未充气椭圆化过程含静默失效修复；观感为代理判断。"}

待定位：["用户反馈目前引用报告转述；需读报告关联的原始用户记录确认原话。"]

核查范围：goal、method、observation、status按原文上下文核对；报告支持历史阶段；用户原话按缺口保留；自动字段定位仍作为检索线索。

### physics:gate1-sweep03-independent-fix-20261030

类型：方法版本及条件限定的历史尝试

目标：消除联合QP把零步误判为收敛导致的整世界冻结，保留既有安全保护。

做法：当联合QP最佳结果仍为零步而跟踪项非零时，不宣告收敛，继续迭代，40次上限不变。

条件：A4 sweep0.3，ROLLBACK=0、GEOM=1、窗口900002；同时有idle、dragcorner、corner及1800帧流的对照；候选为旧worktree基底加未提交zero-step.patch。

观察与结论：idle冻结帧158→0、dragcorner 177→0、corner 428→0；sweep0.3旧HEAD在1241帧拒绝，单合gate1后1250–1500共251帧世界零位移，球被移动窗压扁后gate2自接触将可行步长设为0。gate1独立修复不能解决该场景。

采用状态：gate1不单独合入；原记录要求与gate2修复一起解决。workflow7的pin是后续独立尝试，其真实自交仍阻断，不能将二者作为同一patch或把所有后续方案判失败。

代码身份：{"dirty_patch_path": "~/Documents/Dev/BalloonSpace/data/test-data/untracked/h1-continuation-20261030/eval-zerostep/zero-step.patch", "mapped_20261115": "c9d2c17499082f261776d082d2d6b5e864470363", "note": "HEAD只标识工作树已提交基底，实际候选依赖单独patch；映射后的commit不自动包含dirty差异。", "old_worktree_head": "a060b238e7a52d5ac3fa3eb850464c0a9b30c5a7", "patch_sha256": "c19cb408eaad17fcf426a5123f9e17addfa9487eaab35a0e19d744abcc9a1d62"}

来源：[{"lines": "138-154", "path": "data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/PROGRESS.md", "type": "原工作进展及复核结果"}, {"lines": "210-215", "path": "data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/PROGRESS.md", "type": "后续独立pin方案与反例"}, {"path": "data/investigations/project-cleanup-audit-20261115/preservation/runs/20261115T101325Z-8a8af3c4/route-bindings.jsonl", "route_id": "gate1独立修复后冻结", "type": "保全索引与A4条件"}, {"lines": "34-45", "path": "data/investigations/project-cleanup-audit-20261115/preservation/worktree-experiment-lessons.md", "type": "工作树源码与patch入口"}]

待定位：原harness逐帧数据本轮未恢复；后续独立G2或组合修复需按各自输入与开关阅读，不能推断当前1.5.17采用或用户体验。

核查范围：原工作进展文档存在；patch的来源索引和SHA已定位，读取使用preservation/read_preserved_source.py --source及--sha256；本轮未执行候选。

### physics:q82-reference-definition-comparison

类型：主题参考定义对照导航

目标：为单腔局部充盈选择能避免参考三角翻向的材料目标定义。

做法：对比逐顶点fill拼接参考网格与逐三角fill生成局部度量/面积目标；后者以统一面积偏移对齐单腔气量。

条件：2026-09-27真实notes瘪态；逐顶点0.02s或0.5s输入5%气量差额，逐三角按10s斜率推进120个1/240s物理段。

观察与结论：逐顶点两种输入分别出现66/10个参考三角翻向，均匀瘪态参考0；逐三角120段均提交。逐三角偏移峰值0.0215451110，旧逐顶点0.0846873614；材料参考定义与面积函数不同，数值按各定义解释。

采用状态：当时选择继续逐三角的默认关闭研发实验；临时0.025警戒值用于研发，完整循环、账本及产品画面待续。后续决策307在更长段发现0.059195偏移。

代码身份：{"exact_oid": "未在本条已读决策原文中明确", "historical_topic": "data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27"}

来源：["docs/reviews/external-audit-20261114/DECISION-REGISTER.md:1168-1174", "docs/reviews/external-audit-20261114/DECISION-REGISTER.md:1182", "data/investigations/project-cleanup-audit-20261115/preservation/local-experiment-lessons.md:20"]

待定位：原实验具体源码提交及该方案在当前1.5.17的独立采用身份需继续定位。

核查范围：已读决策304、305、307原文转录；本条是参考定义和历史观测对照导航，相关后续求根/完整循环尝试分列。
