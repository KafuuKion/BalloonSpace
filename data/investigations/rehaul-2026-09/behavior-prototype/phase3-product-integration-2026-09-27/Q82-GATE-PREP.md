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

本次120段诊断用时135.438秒，包含逐段复算分配和三角面积括号。按相同速度外推，2400段注气加480段静置约3248秒，约54分钟，尚未计入机器负载差异。该估算超过本任务30分钟上限，因此没有启动完整诊断；复现命令留待后续明确安排。既有未启用仪表的2400段用时24.2分钟，不能直接替代新仪表的时长估算。

## 未完成和证据边界

还没有新的完整World notes轨迹、标准态静置实测、LF3逐段真实World面积偏移上限、产品图像目检、其它速度或右头光标World轨迹。隔离分配层的分组、顺序和静置结果仅作复用参考。此提交不改World、Kernel、产品默认开关或门限，也没有push或合并。
