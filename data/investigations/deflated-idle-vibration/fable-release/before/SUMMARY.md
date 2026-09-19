# 改前基线摘要（a2，未修改的 main 快照 90fa600）

本文件只记录实测数字，不做归因、不提修法。来源文件均在同目录，路径相对
`data/investigations/deflated-idle-vibration/fable-release/before/`。命令与墙钟秒见 `COMMANDS.md`，
机器信息见 `MACHINE.md`。

## 1. notes 贴墙掰折（`fold-sweep.txt`、`fold-shapes.txt`）

`fold --sweep`（60 格：贴左墙 30 格 + 自由空间 30 格，notes，保持 120 帧）：**60 格全部「从不」交错、
峰对数 0**——贴墙 30 格与自由 30 格在当前 main 上都是 0 交错。这与
`data/investigations/notes-drag-intersection/README.md` 第 10.2 节记录的「改后」列（决策196／此前某轨
的修法已生效）逐格一致：该 README 的「改前」列（24/30 格交错）已经不是当前 main 的状态。

`fold --shapes`（7 形状 × 贴墙／自由）：round／heart／notes／treble／donut／rabbit-cookie 六个形状
在贴墙与自由两种场景下均 0 交错；**唯独 bunny 例外**——贴墙第 10 帧出现 1 对交错（峰穿透 3.7 mm），
自由空间第 11 帧 1 对（峰穿透 2.5 mm）。七形状里只测了这一个手势（掰折），未测 bunny 在其他手势下
是否也有交错；只如实记录这一格非零。

## 2. 放气态拖拽与挤压（`df-grab.txt`、`df-pair.txt`、`df-kink.txt`、`df-jitter.txt`）

`df --grab`（3 场景 × 7 形状 × std/empty，`base` 变体）：treble、notes 摘录（跟随率 = 光标位移之外
球心实际跟上的比例，1.000 为完全跟手）：

| 场景 | 形状 | 状态 | 跟随率 | 末跟随误差mm | 合力均_N |
|---|---|---|---|---|---|
| free | treble | std | 0.909 | 72.8 | 0.028 |
| free | treble | empty | 0.917 | 27.2 | 0.002 |
| free | notes | std | 0.955 | 19.3 | 0.026 |
| free | notes | empty | 0.956 | 14.6 | 0.003 |
| floor | treble | std | 0.947 | 77.5 | 0.036 |
| floor | treble | empty | 0.906 | 35.6 | 0.011 |
| floor | notes | std | 0.955 | 19.1 | 0.034 |
| floor | notes | empty | 0.914 | 28.3 | 0.010 |
| pair | treble | std | 0.951 | 49.5 | 0.035 |
| pair | treble | empty | 0.643 | 115.4 | 0.020 |
| pair | notes | std | 0.917 | 36.2 | 0.038 |
| pair | notes | empty | 0.710 | 91.5 | 0.022 |

`pair` 场景放气态（empty）跟随率明显低于 `free`／`floor`（treble 0.643、notes 0.710），且自穿透衰减最小值
（表中未列全部列，见原文件）在这些行低于 1.0，说明两球接触时放气态跟手比单球差；这与决策214记录的
「两只放气球剧烈异常移动」同一类现象，未重新归因。全表另有一条 stderr 告警
`气球1进入不可恢复状态，已复位并退避到后方`（在 `free/bunny/std` 附近打印，未定位具体是哪一行）。

`df --pair`（600 帧，多对形状 × empty/std，`a`/`off` 两种修法开关）：本次只跑了默认参数（`modes a,off`，
`scenarios dd,ds`），**`a` 与 `off` 两行在全部列上逐位相同**（例如 `treble/empty × bunny/empty`：末间隙
173.06 mm、A 路程 564.7 mm、末最大顶点速 877.8 mm/s、峰质心速 593.8 mm/s，两个修法行完全一样），
说明该修法开关在这组场景里当前不生效／候选对为 0（陷入对列 15，但 `a` 与 `off` 结果相同）。运行中出现
两条 stderr 告警（`气球2进入不可恢复状态，已复位并退避到后方`），出现在前两行输出附近。

`df --kink`（静置多边形锯齿，含自交边对）：

| 形状 | 状态 | 符号交替率 | 尖角占比60° | 平均外角° | 自交边对 | 末顶点速mm/s |
|---|---|---|---|---|---|---|
| treble | std | 0.156 | 0.056 | 17.3 | 0 | 5.87 |
| **treble** | **empty** | **0.756** | **0.900** | **115.3** | **7** | **740.49** |
| notes | std | 0.089 | 0.022 | 13.4 | 0 | 21.07 |
| notes | empty | 0.222 | 0.089 | 19.4 | 0 | 115.40 |

**treble 放气态静置存在 7 对真自交边、末顶点速度 740.49 mm/s**（而 notes 放气态自交边对为 0，末顶点速
115.40 mm/s）——这与任务描述里「半毫米自碰撞诊断该场景自交 0」是不同的场景（那是 `diagnosticsCapsuleRadius`
诊断口径，这里是产品默认 `selfCapsuleRadius=0.016` 下 `df --kink` 的静置读数）。如实记录，未做归因。

`df --jitter --states std,empty`（floor 场景，深度 0.70/0.90，5 种变体）treble/notes 摘录（`全身二阶差_mm`
是相邻帧刚体对齐位移的二阶差，`base` = 产品默认）：

| 形状 | 状态 | 深度 | 变体 | 全身RMS_mm/帧 | 全身二阶差_mm | CCD/帧 | 解缠/帧 |
|---|---|---|---|---|---|---|---|
| treble | empty | 0.70 | base | 1.6649 | 1.7450 | 9.15 | 2.00 |
| treble | empty | 0.90 | base | 1.7942 | 1.9204 | 12.43 | 2.80 |
| notes | empty | 0.70 | base | 0.7945 | 0.5751 | 0.05 | 0.00 |
| notes | empty | 0.90 | base | 0.9462 | 0.7450 | 0.09 | 0.00 |
| treble | std | 0.70/0.90 | base | 0.0037/0.0024 | 0.0001/0.0001 | 0.00 | 0.00 |
| notes | std | 0.70/0.90 | base | 0.0583/0.0497 | 0.0008/0.0021 | 0.00 | 0.00 |

放气态（empty）下 treble 每帧 CCD 命中 9 到 12 次、解缠 2 到 3 次，标准态（std）两者恒为 0；notes 放气态
CCD／解缠命中远低于 treble（≤0.09）。

## 3. 耳接触分离（`ear-sweep.txt`，96 例，bunny 默认态静止吸 round/rabbit-cookie 放气态）

96 例期望值确认：round 48 例 + rabbit-cookie 48 例 = 96（源文件按行数核对）。原始 stdout 里有 4 行异步
`退避到后方` 的 stderr 消息与其中 1 行数据交叉打印，把该行截成两段；两段拼回后 22 个字段齐全，**不是数据
丢失，只是 stdout/stderr 交织的文本外观问题**（已用脚本重建，见下方复核）。

拼回后 96 行全部可解析，**最后一列「600 帧后分离」= 否（未分离）的只有 1 例**：`round／slot／throw／
速度1.50／末一致度0.169`。`docs/development-guide.md` 决策214原文记「`ear_capture_main --sweep`
96 例未分离 2、与改前逐行一致」——**本次实测未分离数为 1，与决策214记录的 2 不一致**，两者用的是同一条
命令（默认速度、`--frames 600`）。本报告只如实记录这一差异，不重新归因，留给下一步的人核对
（可能来源：决策214之后的某次改动改变了这一例；或决策214记录本身的口径与「600帧后分离」列不同）。

## 4. 按压与循环（`press-*.txt`）

- `press --quasi --grab 5`：`indent_mm = 20.09`、`max_lambda = 5.957`（守门 20.10 mm，-0.05%，与
  `docs/development-guide.md` 决策215记录的「20.09（干净 HEAD 同命令 20.10，-0.05%）」逐位一致）。
- `press --bounce`（round 对 round，A 被挤压后松手）：松手 2 s 后 A 宽度恢复到 326.1 mm（原 304.8 mm，
  +7.0%，未完全收敛回原值）、B 304.8 mm（未变）；峰值质心速度 A 0.564 m/s、B 0.189 m/s、相对
  0.426 m/s。
- `press --cycle treble`：放空最大单帧位移 24.6 mm（第29帧）λ最大5.81；重新打结后充到标准最大单帧位移
  38.4 mm（第0帧，打结瞬间的阶跃）λ最大4.36，面积比1.000（恢复到标准）。
- `press --cycle notes`：放空最大单帧位移23.6 mm（第29帧）λ最大4.31；重新打结后充到标准最大单帧位移
  30.6 mm（第0帧）λ最大4.36，面积比0.994（未完全到1.000，差0.6%）。
- `press --cycle bunny`：放空最大单帧位移28.7 mm（第33帧）λ最大4.39；重新打结后充到标准最大单帧位移
  28.8 mm（第0帧）λ最大4.37，面积比1.000。
- `press --pressdrag 5 --shape treble`：末尾（第88帧）面积比0.993、λ8.40、自交对**0**、腔间自交**0**。
- `press --pressdrag 5 --shape notes`：末尾（第88帧）面积比1.000、λ5.31、自交对**0**、腔间自交**0**。

三形状放气再充气都能回到接近标准面积比（1.000／0.994／1.000），pressdrag 场景下 treble、notes 全程无
自交——这两条是「放气后可再充气恢复」「细部相互接触可分离」在本组具体探针下的现状基线。

## 5. 颈部（`nc-scan-treble.txt`、`nc-scan-notes.txt`）

原文件已整份保存（各20行，含表头说明与逐档扫描表）。摘一条读法示例：treble、top场景、目标压缩比0.90
时，全球λ峰8.85、颈根λ由4.36→5.81、窗口力6.6N；notes 的对应表见文件本身（两文件字段与口径完全一致，
未在本摘要重复展开）。

## 6. 参考对照 A 到 E（`reference-before.json`、`reference-before-compare.md`）

**任务给出的字面 md5 命令（不剥离字段）在本机不可复现**：连续两次运行 `harness A B C D E` 得到的原始
JSON md5 分别是 `3fb7813244321f5202442f560af4ea0b` 与 `326300698b7680529b1bfe8f0c58bc0e`——**逐次不同**，
因为 JSON 里的 `elapsedSeconds` 字段是 `DispatchTime.now()` 测的墙钟耗时（`scripts/dev/harness_main.swift`
第16、21、60行），每次运行必然不同，不存在能稳定复现的「原始」md5。**既不等于任务给出的期望值
`5f3d81379cfd2a76207b7d702f27de96`，也不可能等于任何固定值。**

`docs/development-guide.md`（约700行）记录的项目内既有约定是「去掉 `elapsedSeconds` 后 md5」。按此口径，
本次两次运行的 stripped md5 都是 `bdcf5a12deee0385682f45ed7305dacd`（稳定复现，两次逐位相同）。这个值
**与决策214记录的「A 到 E md5 bdcf5a12deee0385682f45ed7305dacd 逐位相同」完全一致**，但**与决策215／217
记录的「5f3d81379cfd2a76207b7d702f27de96」不一致**（后者正是任务给出的期望值）。三条决策原文见
`docs/development-guide.md` 第836到839行。本报告只如实记录这一分歧，不判断哪个是「正确」基线，留给
实施修复的一方核对是否需要重建参考。

`compare_reference.py` 对本次 `reference-before.json` 的判定：**68 项、0 失败**（`reference-before-compare.md`
末尾 `failures=0`），与决策215所记数量一致。

## 7. C2 静置探针原样（`idle-seven-main.csv`，未改动的 `scripts/dev/deflated_idle_main.swift`）

墙钟 8.21 s（7 形状 × 1320 帧 = 9240 帧，约 0.888 ms/帧，含每形状结束时的谱分析与阶段汇总开销，
不是纯物理步进耗时；与机器同期负载共享，见 `MACHINE.md`）。

七形状 hold 段峰值（600 帧，与 `corrected/baseline-seven.csv` 逐值比对）：

| 形状 | max deformation_velocity_rms (m/s) | max_speed (m/s) | 与corrected/baseline-seven.csv是否一致 |
|---|---|---|---|
| round | 0.00000790 | 0.00019880 | 一致 |
| heart | 0.00001815 | 0.00042890 | 一致 |
| **treble** | **0.10162221** | 1.08654487 | 一致 |
| **notes** | **0.04568091** | 0.24123989 | 一致 |
| donut | 0.00045547 | 0.01012952 | 一致 |
| bunny | 0.00126136 | 0.02780121 | 一致 |
| rabbit-cookie | 0.00001884 | 0.00102820 | 一致 |

对照 PowerGovernor 静止阈值 0.005 m/s（`max_speed_mps`）：treble（1.087）、notes（0.241）远超阈值，
其余五形状（≤0.028）都在阈值以下。

**逐行核对**：`shape,run,phase,frame` 之外的全部列（centroid、max_speed_mps、
deformation_velocity_rms_mps、area_m2、lambda_max、self_crossings、clamp_count、centroid_jump_m）与
`corrected/baseline-seven.csv` **9240 条数据行逐字节相同**（`diff` 后仅 `deformation_second_difference_rms_m`
一列有差异，其余列 diff 无输出）。

**`deformation_second_difference_rms_m` 列与 corrected/ 不一致，如实记录两点**：
1. 当前 `scripts/dev/deflated_idle_main.swift`（第215行附近）只在 `phase == "hold"` 时计算这一列，
   `standard`/`empty` 阶段恒为 `0.000000000`；而 `corrected/baseline-seven.csv` 在这两个阶段有非零值
   （例如 round/standard/frame 3 该列为 `0.000120307`）。
2. 即使在 hold 阶段内，数值也不同，例如 treble/hold/frame 1320：本次 `0.000921491`，
   `corrected/baseline-seven.csv` 为 `0.001879000`（约2.04倍）；round/heart/donut/rabbit-cookie 因
   hold 段本身接近静止，该列两边都接近0，未见可辨差异。

以上说明 `corrected/baseline-seven.csv` **不是**用当前 90fa600 上的 `scripts/dev/deflated_idle_main.swift`
逐字节原样生成的（至少这一列的计算逻辑不同版本）；README 第23行提到修正后用的是另一个可执行文件
`corrected-idle`（存放于 `/private/tmp/balloon-c2-probe`，本机未留存，无法直接比对源码差异）。**除这一列外
其余全部物理量（含本任务最关心的 `deformation_velocity_rms_mps` 与 `max_speed_mps`）逐位一致**，
`treble` 的 `0.10162` m/s 与任务描述给出的数字吻合。本报告不深挖第二阶差列的历史版本差异，留给后续
按需处理。

## 8. 机器与构建

见 `MACHINE.md`。

## 探针可跑性核对

六个探针（`fold`／`df`／`ear`／`press`／`nc`／`idle`）与默认 `harness_main.swift`（A到E）全部编译成功、
全部按文档给出的用法跑通，输出格式与各自源文件头部注释/README描述一致，没有探针跑不起来。
唯一格式上的意外是 `ear-sweep.txt` 里 stderr 的 `退避到后方` 消息与 stdout 数据行交织，导致 1/96 行文本
需要手工拼接才能解析（见第3节），不是探针本身的运行失败。
