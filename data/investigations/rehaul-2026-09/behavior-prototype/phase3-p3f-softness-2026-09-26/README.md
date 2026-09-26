# P3-F每球全局柔软度，2026-09-26

## 目标与基点

从P3-H稳定提交`488bad3`实施第三阶段设计F节。分支为`codex/v2-p3f-softness-2026-09-26`，独立工作树为`.claude/worktrees/v2-p3f-softness-2026-09-26`。依据是`docs/handoff/v2-world-phase3-design-2026-09-23.md`的F、J、K节，`docs/requirements-open-questions.md`的Q3、Q4、Q27，以及`docs/v2-vs-v1-differences.md`柔软度条目。1.x对照是`Sources/BalloonCore/LatexLaw.swift`的`SoftnessMapping`、`PhysicsWorld.swift`的`currentOptions`和`beginFrame`、`Region.swift`的`equilibriumArea`。

## 实现范围

- World为每球记录已提交的s、k_r、ρ以及命令到达时的形态快照；三条目标通道各自线性过渡至少0.5秒。目标低于5且当前ρ为0时立即拍快照，此段k_r保持命令到达值。ρ回到0且目标不再低于5后清除快照。
- 气体映射按段终点k_r重建；s=100时k_r=0，s=0冻结体积的理想气体压强、化学势和质量口径按Q4处理。`toMax`在目标s=0时禁用。
- Kernel的材料模量为`k_μ(s)×[1+99ρ]`倍，局部和共享面积柔度为`1-ρ+ρ/100`倍；三角形度量、局部面积目标和共享腔面积目标与快照按ρ混合。球间、球窗、地面与自接触势垒用相同的有效模量。惯性质量不乘刚度因子。
- 每段把`Φ(x1;s1)-Φ(x1;s0)`记录为`softnessChangeWork`并纳入输入账本，比较时固定已接受的位置与气量。s=50保留原有装配路径。

## 原始证据与处理

- 短门原始输出保存在`math/focused-debug.log`（Swift6的`-Onone -warnings-as-errors`编译后，设置`WORLD_TESTS_ONLY="S1 S2 S3a S3b S3c S4 S4b S5 GS1a GS1b GS8 GS9 W1 W6"`运行）和`math/focused-green.log`（`math/run-focused.sh`的`-O`运行）。输入是工作树中的Swift源文件与仓库内气球资产。每个门独立打印`PASS`或`FAIL`，末行是总数。
- 四个故障变异为RS1硬切冻结、RS2不用快照形状、RS3在100残留张力、RS4延迟拍快照并实时抬高k_r。原始变异说明在`phase3-integration-bfd-2026-09-24/math/tools/manual/RS*.py`，由同目录`tools/mkdiff.py`生成`red-RS*.diff`；`red-registry.tsv`登记预期击杀门S1、S3b、S4、S3a。重生脚本`regen.sh`和登记生成器已包含四项。
- 生成变异diff的精确命令：`cd data/investigations/rehaul-2026-09/behavior-prototype && for n in RS1 RS2 RS3 RS4; do python3 phase3-integration-bfd-2026-09-24/math/tools/mkdiff.py . phase3-integration-bfd-2026-09-24/math/red-$n.diff phase3-integration-bfd-2026-09-24/math/tools/manual/$n.py; done`。

## 当前结果

Swift6的完整World与Kernel独立类型检查通过。Debug与`-O`定向门各14/14，其中新增S1、S2、S3a、S3b、S3c、S4、S4b、S5为8/8，受影响基线W1、W6、GS1a、GS1b、GS8、GS9为6/6；原始日志分别见`math/focused-debug.log`、`math/focused-green.log`。S3c在50→0的斜坡里气室体积漂移0，加约50%气量后压力相对误差0、去平移形态RMS0、重量误差约1.7e-18kg。S4b确认World在s=100使用k_r=0的气体表与目标面积。四个新增红控的diff已成功生成且对当前源码`patch --dry-run`通过；逐项变异编译运行与全量回归尚未启动，不能据此声称红控或全量通过。

## 待验与运行命令

需求方通知恢复长时间测试后，先在本工作树执行短绿门：`MATH_SCRATCH=/tmp/balloon-p3f-softness bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3f-softness-2026-09-26/math/run-focused.sh`。四个新增红控：`MATH_SCRATCH=/tmp/balloon-p3f-red bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3f-softness-2026-09-26/math/run-red.sh RS1 RS2 RS3 RS4`。脚本各自逐项增量写日志，红控要求其登记门出现`FAIL`。

设计S3的窗口压迫、S4的轮廓Hausdorff目检、S5的十次逐档命令、SD1的20/50/80局部形变梯度、SD2的刚体碰撞还需长动态与视觉证据；与316个既有红控合跑的全量回归由编排者安排。若刚体窗口碰撞的Newton因R=100失败，按设计先量outer次数与条件数，再决定是否降低R并登记，不能静默换模型。
