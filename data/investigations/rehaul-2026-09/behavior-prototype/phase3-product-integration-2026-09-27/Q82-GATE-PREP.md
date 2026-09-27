# Q82真实notes轨迹诊断准备（2026-09-27）

## 本次改动

只改`Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift`和本记录。新增显式环境变量`P3LF_Q82_DIAGNOSTICS=1`后，notes真实World轨迹仍按10秒输入至标准单腔气量推进，并在之后静置2秒；每秒写出44个区域索引及fill、该秒逐段`materialTriangleFill`的最大绝对delta和最大相对面积残差，静置第1秒和第2秒各输出一次所有区域fill。设置`P3LF_Q82_DIAGNOSTICS_LOG`时，每行同步追加到该文件，进程中断仍可保留已完成秒数。未设置诊断变量时，既有默认120段短测及`P3LF_LONG_TRAJECTORY=1`的10秒轨迹保持原行为。

可用`P3LF_Q82_DIAGNOSTICS_PIECES=120`将诊断限定在最多120段，用于读仪表和做短门；该短档为0.5秒输入，不追加2秒静置。超过120会失败，避免误把长测当短门。

## 复用的旧证据

- 真实World层已有notes从fill0.05以10秒斜率到标准单腔气量的2400/2400段提交，气量0.734055152mol，墙钟1452.050秒；当时只打印每秒fill最小/最大值，没有逐三角指标或静置。原始输出：`math/q82-notes-full-physical-trajectory.log`。
- 逐三角局部材料参考和面积目标此前在真实notes上120/120段提交；段末fill为0.014834至0.498289，输入气量0.044158595mol。原始输出：`math/q82-deflated-notes-world-short.log`。
- 隔离分配层已有notes κ气嘴10秒、3秒、0.5秒及单次充气的区域分组、局部性、连接区回挤和标准气量后静置2秒验证。notes标准态静置后全区fill范围0.498861至0.504847，已接受分组方向为`LH>LS>BL>BR>RH>RS`，右侧细序是RH先于RS。右头光标方向及bunny范围见Q82原裁决记录。证据原始位置为独立工作树`.claude/worktrees/v2-p3d2a-chain-followup-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-chain-followup-2026-09-26/README.md`及其`results/`；对应隔离层提交为`56739cb`和`eb08fb6`。这些不是World物理证据。

## 本次短门

分支从`b4928beac4fe698f654dad3c687389ebe03e6a86`创建为`codex/q82-gate-prep-2026-09-27`，独立worktree为`~/.codex/worktrees/q82-gate-prep/BalloonSpace`。

编译与现有World短门：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q82-gate-prep-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-q82-gate-prep-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-q82-gate-prep-build --filter WorldLocalFillIntegrationTests/testOptInNotesLocalFillCommitsWithGasAndKeepsDefaultOff`。首次全量构建51.60秒，1/1通过，World短门用时0.525秒。普通沙盒运行SwiftPM manifest被系统拒绝，带`--disable-sandbox`后正常。

真实notes仪表短门命令：`P3LF_NECK_ASSETS=~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets P3LF_Q82_DIAGNOSTICS=1 P3LF_Q82_DIAGNOSTICS_PIECES=120 CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q82-gate-prep-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-q82-gate-prep-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-q82-gate-prep-build --filter WorldLocalFillIntegrationTests/testExternalNotesDeflatedPhysicalProgressWhenProvided`。120段真实notes轨迹1/1通过，耗时135.438秒。首个0.5秒摘要包含44个区域值、`maxAbsTriangleDelta=0.021545111046647542`和`maxTriangleAreaResidualRelative=3.8644258176109786e-16`。首次尝试使用平铺资产目录，测试在加载文件时失败，未执行物理段；上述正确的七形状目录命令已通过。

## 完整诊断复现与时长边界

完整诊断需要在repo根目录执行以下单行命令；`P3LF_Q82_DIAGNOSTICS_LOG`会将每秒结果增量写入可恢复日志：`P3LF_NECK_ASSETS=~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets P3LF_Q82_DIAGNOSTICS=1 P3LF_Q82_DIAGNOSTICS_LOG="$PWD/data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/math/q82-notes-full-diagnostic.log" CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q82-gate-prep-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-q82-gate-prep-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-q82-gate-prep-build --filter WorldLocalFillIntegrationTests/testExternalNotesDeflatedPhysicalProgressWhenProvided`。

首次120段诊断用时135.438秒，诊断侧曾重复计算区域分配。随后改为World段提交后读取已提交fill和气量目标，不再重复调用`allocate`；提交后读数与旧120段仪表逐位一致。加入delta并排、邻接三角差异诊断后的120段短门用时116.323秒。按此速度外推，2400段注气加480段静置约2792秒，约46.5分钟，尚未计入机器负载差异。该估算仍超过30分钟，因此没有启动完整诊断；复现命令留待后续明确安排。既有未启用仪表的2400段用时24.2分钟，不能直接替代新仪表的时长估算。

## 未完成和证据边界

还没有新的完整World notes轨迹、标准态静置实测、LF3逐段真实World面积偏移上限、产品图像目检、其它速度或右头光标World轨迹。隔离分配层的分组、顺序和静置结果仅作复用参考。此提交不改World、Kernel、产品默认开关或门限，也没有push或合并。

## 第120段delta及fill口径对照

在同一notes瘪态输入前120段上，`max(abs(materialTriangleFill.delta))`出现在第120段，targetArea为0.01561814309287805m²，已提交44个区域fill范围为0.014834433097993413至0.4982887008090945。此段的`materialTriangleFill.delta=0.021545111046647542`，其目标面积相对残差为0；用同一已提交区域fill与目标重算旧`vertexFill`，其`delta=0.08468736136523618`，面积相对残差也为0。两者各自的最大绝对值均出现在第120段。World已提交状态版本与首次诊断版的峰值段、目标面积、fill范围及两个delta完全一致，详见两份原始日志。

LF3原定义见`docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md`第3.1节及门表：`vertexFill`先由`ω_ik`把区域fill平滑到顶点，再向所有顶点fill加共同`δ`，截断后对顶点插值网格面积求根；面积相对误差门为1e-12，且LF3的`max|δ|`门为0.02。当前World材料目标不是这一顶点场，而是先把顶点fill平均到每个三角形，再对三角fill施加共同偏移并按各自三态三角几何求面积。因此二者都是无量纲fill偏移且都用于面积对齐，但作用对象、基准fill和面积函数不同，数值不能互换。0.02是旧`vertexFill`定义下的正式LF3门；把它直接套到新的三角delta只能作为保守类比检查。若按类比，当前三角delta 0.021545略高于0.02；旧顶点delta则为0.084687。现阶段不能据此宣布新World实现已通过或未通过正式LF3，需要针对逐三角目标确认适用的偏移门，同时保留单腔目标面积精度要求。

在同一个第120段做纯诊断：令每个三角直接使用`partition.triangleRegion[ti]`指定区域的fill、不做统一偏移，其面积相对目标残差为1.0555081416640928e-12，绝对差1.6485077192207598e-14m²，邻接三角最大fill差为0.4309139583793707；当前平滑三角fill的邻接最大差为0.04635258772683706。直接区域归属减少了统一平移需求，但其边界跳差约为平滑结果的9.3倍，且本次数值面积残差略高于LF3的1e-12面积门。两种fill跳差都没有本次裁决的独立门限，数字只说明此notes、此时点的边界变化，不能单独判作产品缺陷或普遍性质。

新增原始数据：`math/q82-notes-triangle-vs-vertex-delta-120.log`（诊断初版）；`math/q82-notes-triangle-vs-vertex-delta-committed-state-120.log`（确认改为读取World提交状态后的数值一致）；`math/q82-notes-triangle-region-comparison-120.log`（最终区域归属对照）。三次运行每次最多120个物理段，最终一轮1/1通过、World门用时116.323秒。没有执行更长轨迹。
