# 线程 AV（pressknot）接手指引：按住按压时结口起折

更新：2026-12-06 22:35（+08）。分支 `claude/2d-pressknot`，工作树 `data/worktrees/pressknot`，基线 `16275c2a`。
本线程**只做了诊断与一个默认关的诊断原型，没有修好问题**。产品默认物理一位未变。

## 1. 目标与用户需求

- 需求来源：`docs/requirements/confirmed-current.md` 第 25–33 行「2026-12-06 用户对按压力度默认值与范围的裁决」第 1–5 条。
- 现状：⌘ 按压（`applySurfaceForce`）默认 30 N（范围 0–50 N）。Q44 的旧标定（约 2 cm 凹坑）在 App 世界需约 450 N，而 **70 N 起结口起折**，270 N 时 Round/Heart 结口缠成 3.9–4.4 mm 的折并整段按住期间保持（可见尖刺）。用户原则：**尖刺不可接受**。
- 本任务目标：(1) 证实或否定机理「按住分支不自平衡 → 刚体按住把整只球拉回 → 轻的颈与结口受到约 F／(球＋手质量) 的整体惯性」；(2) 若成立，做一个通用、默认关的选项，使 270 N 时七个形状按压与拉扯的结口折高 < 0.5 mm（`prodBoostedDefaultForceKeepsTheKnotClean` 的量法），且凹坑深度不明显变、自由运动手感不变、关时 ident-g 全同。
- **默认值不许改**（30 N / 0–50 N 由用户决定）。

## 2. 发现（数字与位置）

### 2.1 代码路径（读码，已核实）

- App 每次按压同时发 `grabBegin` 与 `surfaceForceBegin`。`Sources/BalloonCore/PhysicsWorld.swift:1785` 起：按压开始时把抓取锚点换成**按质量加权的整只球锚点**（权重为球自身质量，不含手）。
- `applyGrabSpring` 开头（约 3752–3757 行）：同一只球有按压时**跳过抓取弹簧**。
- `applySurfaceForce`（`PhysicsWorld.swift:4157`）：`constrainedBody`（`:4244`，有抓取且未钉住）时**不做自平衡**，净力 F 全部加在受力面上；受力面带 0.3 kg 手质量（`PhysicsSettings.swift:308` `surfaceForceHandMass`）。
- 附着阶段（`PhysicsWorld.swift:5707` 起「Command holds the body frame」）：每子步先去掉最佳拟合转动，再 `b.body.translate(by: delta)` 把整只球平移回目标。`SoftBalloon.translate`（`SoftBalloon.swift:3997`）**只改位置不改上一位置**，所以这一平移等于给每个顶点一个相同的速度冲量 → 对所有顶点是一个**均匀加速度场**。F 碰不到的颈与结口只能靠自己的膜被拖着走。

### 2.2 测量（探针 reqj press/pull，`BS_PRESSTRACE=1`）

探针 reqj 的凹坑与需求文档一致（Round 270 N 11.98 mm，heart 17.25，donut 16.83，bunny 25.59，notes 52.21，rabbit-cookie 23.85，treble 28.97），说明探针复现的就是 App 世界。

1. **按住场大小**：270 N 稳态时按住平移约 41 mm/帧；平均加速度 Round 595 m/s²、Heart 698 m/s²；100 N 时 228 / 262 m/s²。与 F 成正比，约 F／(球＋手)。Round 含手总质量 334.65 g（stage dump 打印）。
2. **折的位置与时刻**：Round press270 折在 v32/33（颈上、距结口约 19 mm），按压第 4–5 帧、凹坑约 5 mm 时出现并一直保持（约 3.4–3.6 mm）。Round 的气嘴区只有 6 个顶点（163..2：根 163/2，结 164/1，唇 165/0），**可见的颈属于主腔区域**。
3. **逐阶段（stage dump，Round press270，第 123 帧 = 按压第 3 帧，力仍在斜坡上，每帧 4 子步）**：颈顶点 v31–34 在「预测」阶段只动 0.02–0.26 mm（F 碰不到）；「膜」阶段被拖 −1.3～−1.9 mm（x）；「面积」阶段再 −0.9～−1.3 mm（x）、−0.6～−0.9 mm（y）；「附着」（按住平移）把它们推回 +1.8～+2.6 mm（x）、+0.8～+1.2 mm（y）。v32 的转角在第一个子步里 24°→57°（膜）→93°（面积），形状阶段修回；形状阶段后的转角随力增大 23→30→39→51°。
4. **因果实验**（选项 `commandHoldReactsOnChamber`，见第 3 节）：
   - 版本 p-opt1（只把结、唇 4 个顶点排除在反作用之外）：按住平移降到 <1 mm/帧，但 270 N 的折**不变**（Round 3.65→3.62 mm，Heart 5.80→4.43 mm）——因为颈仍在场里。
   - 版本 p-opt2（= 提交 9e8d2577：再排除资产的局部颈材料边 `localNeckRestLengths`）：Round、Heart 在 30/100/270 N 按压与拉扯**所有折归零**。
   - **拉扯在相同或更大外凸下无折**：Round pull1000 外凸 35.7 mm 折 0（现行 pull270 外凸 29 mm 折 4.8 mm）；Heart pull1000 外凸 44 mm 折 0（现行 pull270 50 mm 折 5.1 mm）。**结论：拉扯的折由颈上的整体惯性场造成（已证）。**
   - **按压在相近凹坑下仍有折**：Round press1000 凹坑 8.4 mm、折 4.06 mm（v161，距结口 5 mm）；Heart press1000 凹坑 12.7 mm、折 2.76 mm。**按压另有第二个原因（未证）**。该对比有混杂：p-opt2 的掩码过宽，反作用落在受力面附近。
   - 渲染帧（p-opt1，`BS_KNOT_ZOOM=0.08`）：按压时颈被压成 S 形，嘴部鼓成约 23×21 mm 的泡，结点处成尖角。**未证的假设**：凹坑挤出的气体顶进软颈。
5. **推论（未证）**：按住场同样作用在 0.3 kg 手质量上，真正压在球皮上的只有约 M／(M＋m_手) ≈ 10% 的 F，这可能是 App 凹坑比 Q44 自平衡分支标定（20 N 约 2 cm）硬得多的原因。

### 2.3 七形状表（p-opt2，关 → 开；折高 / 凹坑，mm；拉扯凹坑为负 = 外凸）

| 形状 | press30 | press100 | press270 | pull30 | pull100 | pull270 |
|---|---|---|---|---|---|---|
| round 关 | 0 / 1.28 | 0 / 4.37 | 3.65 / 11.98 | 0 / −3.07 | 0 / −9.78 | 4.80 / −29.04 |
| round 开 | 0 / −0.05 | 0 / 0.11 | 0 / 1.65 | 0 / −1.01 | 0 / −3.32 | 0 / −8.77 |
| heart 关 | 0 / 2.20 | 1.95 / 6.85 | 5.80 / 17.25 | 0 / −4.91 | 1.70 / −16.34 | 5.11 / −50.48 |
| heart 开 | 0 / −0.48 | 0 / −0.96 | 0 / 0.74 | 0 / −1.80 | 0 / −6.28 | 0 / −17.88 |
| donut 关 | 0 / 2.22 | 1.80 / 6.94 | 2.78 / 16.83 | 0 / −5.68 | 1.92 / −19.10 | 3.39 / −50.00 |
| donut 开 | 0 / 1.93 | 0 / 6.15 | 2.63 / 15.24 | 0 / −5.45 | 2.05 / −18.57 | 3.50 / −49.87 |
| bunny 关 | 0 / 3.08 | 1.89 / 9.90 | 4.27 / 25.59 | 0 / −7.42 | 1.99 / −26.40 | 3.15 / −35.23 |
| bunny 开 | 0 / −4.22 | 0 / −11.73 | 2.30 / −16.89 | 0 / −1.77 | 0 / −6.78 | 0 / −18.57 |
| notes 关 | 0 / 8.92 | 0 / 23.85 | 6.07 / 52.21 | 0 / −7.25 | 0 / −23.24 | 5.04 / −66.22 |
| notes 开 | 0 / 5.53 | 0 / 16.81 | 6.02 / 41.69 | 0 / −4.38 | 0 / −14.42 | 8.23 / −57.26 |
| rabbit-cookie 关 | 0 / 3.67 | 0 / 10.49 | 2.10 / 23.85 | 0 / −3.73 | 2.48 / −12.50 | 3.49 / −36.16 |
| rabbit-cookie 开 | 0 / 2.85 | 0 / 8.71 | 0 / 21.08 | 0 / −2.26 | 0 / −7.63 | 0 / −21.18 |
| treble 关 | 0 / 5.06 | 0 / 13.59 | 0 / 28.97 | 0 / −4.31 | 0 / −14.09 | 2.65 / −46.60 |
| treble 开 | 0 / 5.02 | 0 / 13.60 | 0 / 28.78 | 1.52 / −4.32 | 2.72 / −14.15 | 4.42 / −47.16 |

解读：p-opt2 **不能用**。局部颈材料边覆盖 Round 166 个顶点中的 126 个、Heart 199 个中的 116 个，远超可见的颈；反作用只剩约 40 个顶点承担，落在受力面附近，凹坑塌掉（Bunny 甚至变外凸）。Donut、Notes、Treble 的折不变或更差（Treble 30 N 拉扯就出现 1.52 mm 折）。

## 3. 提交与状态

| 提交 | 内容 | 状态 |
|---|---|---|
| `9e8d2577` | `PhysicsWorld.commandHoldReactsOnChamber`（默认关，`PhysicsWorld.swift:4120`；实现 `balanceOnChamber` `:4124`，调用点 `:4279`）；`SoftBalloon.hangingNozzleMask()`（`SoftBalloon.swift:2890`）；只写诊断 `diagnosticCommandHoldTranslation`（`:3732`，在 `:5721` 累加）与 `diagnosticCommandHoldSpared`；探针旋钮 `holdchamber`（`scripts/dev/sidepress-probe/main.swift:211`）与 `BS_PRESSTRACE=1` 逐帧轨迹（`:2638` 起，钩子 `frameTrace` `:2367`） | release 探针已构建；**ident-g（关）对 16275c2a：ALL IDENTICAL**；Swift 测试未跑（没有测试能走到关着的选项；负载约 240 时测试构建要 15 分钟以上）；feelknobs / vscore 未跑（选项不打算打开）。**部分完成：诊断原型，不是修复** |
| 本文件的提交 | 接手指引 | 仅文档 |

冻结的探针（在 tmp，可能被清理，可按第 4 节重建）：`$TMPDIR/balloonspace-claude/pressknot/frozen/p-16275c2a`（基线）、`p-opt1`（只排除气嘴区，未提交的中间版本）、`p-opt2`（= 9e8d2577，之后只改了注释）。

## 4. 重建与复测（逐条命令与预期输出）

以下命令都在工作树根目录执行；`T=$TMPDIR/balloonspace-claude/pressknot`（不存在就 `mkdir -p $T/frozen $T/out`）。

### 4.1 构建并冻结探针

```bash
cd ~/Documents/Dev/BalloonSpace/data/worktrees/pressknot
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release \
  --product sidepress-probe --package-path . --scratch-path $T/build
cp $T/build/release/sidepress-probe $T/frozen/p-$(git rev-parse --short HEAD)
```
预期：`Build complete!`。负载高时 4–15 分钟。若 tmp 里的基线 `p-16275c2a` 丢了：不要在本工作树切分支或 stash；9e8d2577 选项关时已证与 16275c2a 逐位相同（ident-g ALL IDENTICAL），可直接用 `p-9e8d2577` 作为后续改动的 ident-g 基线。

### 4.2 按压/拉扯逐帧轨迹

脚本 `$T/runpress.sh`（tmp 被清时按此重写）：

```bash
#!/bin/bash
# runpress.sh <probe> <outdir> <families> <scenarios> [knobs]
P=$1; O=$2; FAM=$3; SC=$4; K=$5
R=~/Documents/Dev/BalloonSpace/data/worktrees/pressknot
mkdir -p "$O"
for f in ${FAM//,/ }; do
  ( env BS_PRESSTRACE=1 BS_REQJ_FAMILIES=$f BS_REQJ_SCEN=$SC ${K:+BS_KNOBS=$K} "$P" "$R" "$O/$f" 0.6 0.4 3 0 reqj > "$O/$f.out" 2>&1 ) &
done
wait
```

汇总脚本 `$T/summ.py`：对每个 `reqjtrace-*.csv`，取 phase 为 press/pull 的行，打印最大 `fold_mm`（帧、顶点、`fold_to_knot_mm`）、末帧 `fold_mm`、released 阶段最大折、末帧 `dent_mm`、后半段平均 `knot_dx_mm`/`knot_dy_mm` 与 `hold_acc_x`。CSV 列：`frame,phase,fold_mm,fold_v,fold_to_knot_mm,knot_dx_mm,knot_dy_mm,dent_mm,hold_dx_mm,hold_dy_mm,hold_acc_x`，末行 `# spared N of M vertices`。

命令与预期（每组约 15 s）：

```bash
F=round,heart,donut,bunny,notes,rabbit-cookie,treble; S=press30,pull30,press100,pull100,press270,pull270
$T/runpress.sh $T/frozen/p-9e8d2577 $T/out/all-off $F $S ""
$T/runpress.sh $T/frozen/p-9e8d2577 $T/out/all-on2 $F $S holdchamber=1
python3 $T/summ.py $T/out/all-off $T/out/all-on2
```
预期：与第 2.3 节表格逐格一致（关的折与凹坑，开的折与凹坑）；关时 Round press270 `hold acc` ≈ 595 m/s²，Heart ≈ 698；开时 |hold acc| < 5 m/s²；开时 press270 的 spared 行：Round `126 of 166`，Heart `116 of 199`。

相同外凸／凹坑对照：`$T/runpress.sh $T/frozen/p-9e8d2577 $T/out/on2hi round,heart press1000,press2500,pull1000,pull2500 holdchamber=1`，预期 Round pull1000 折 0、外凸 −35.67 mm；Round press1000 折 4.06 mm、凹坑 8.43 mm。

### 4.3 逐阶段 dump

```bash
env BS_STAGEDUMP=round:press270:123-124:31/32/33/34 BS_REQJ_FAMILIES=round BS_REQJ_SCEN=press270 \
  $T/frozen/p-9e8d2577 $PWD $T/out/sd2/off 0.6 0.4 3 0 reqj > $T/out/sd2/off.txt 2>&1
grep "stagedump f123" $T/out/sd2/off.txt | head -14
```
预期：`1预测+膜` 行 v31–34 的 x 约 −1.3～−1.9；`3面积后` 约 −0.9～−1.3；`6.5附着` 约 +1.8～+2.6；首个子步 `3面积后` 的 `turn 93 @v32`。帧号规则：出生后 settle 120 帧（n=1..120），按压从 n=121 开始。

### 4.4 渲染帧

```bash
env BS_FRAMES=$T/out/fr/off BS_KNOT_ZOOM=0.08 BS_REQJ_FAMILIES=round BS_REQJ_SCEN=press270 \
  $T/frozen/p-9e8d2577 $PWD $T/out/fr/offd 0.6 0.4 3 0 reqj
```
每 2 帧一张：`00058.png` 为静止（直颈、结口在下），`00080.png` 为按压中（颈成 S、嘴鼓泡）。

### 4.5 ident-g

```bash
BS_GATE_TMP=$T/gates bash scripts/dev/gates/ident-g.sh <标签> $T/frozen/p-16275c2a $T/frozen/p-<新sha>
```
预期末行 `ALL IDENTICAL`（选项关时）。注意 ident-g 不跑 press 场景；关时代码路径是 `if constrainedBody, PhysicsWorld.commandHoldReactsOnChamber`，不进入。

## 5. 下一步（按顺序，每步带判据）

1. **做真正的「颈」权重，替代 `hangingNozzleMask`。** 通用做法（不分族）：从颈根 `rootA/rootB` 沿外环向结口方向，按弧长给平滑权重（参考 `SoftBalloon.referenceNeckResponseWeights` 的 smoothstep 写法），或取「距结口中点弧长 ≤ 颈长」的顶点，颈长用探针 `neckLengths` 的 lenA（Round 静止约 33 mm）。反作用按 `(1 − 颈权重) × solverMasses` 分摊。
   - 成功：Round spared 数在 20–60 之间（不是 126）；七形状 press/pull 270 N 的凹坑与关时相差 ≤ 15%；Round、Heart pull270 折 < 0.5 mm。
   - 失败：任一形状凹坑塌掉或反向（如 Bunny 变外凸），或某形状新出现折（对比关时为 0 的格子）。
2. **查按压的第二个原因。** 用 4.3 节命令，帧改 123–130，盯 v161–165 与 v30–35，看哪个阶段（膜、面积、形状、附着）把结口附近推成尖角；对比 p-9e8d2577 开与关。验证「凹坑挤出的气体顶进软颈」：看面积阶段在颈上的位移方向是否朝外（颈变粗），以及 samples 里 `wMin`、`lenA` 的变化。
   - 成功：找到一个阶段，其位移能解释 ≥ 80% 的折高增长，并能给出通用（不分族）的修正思路。
3. **按 `prodBoostedDefaultForceKeepsTheKnotClean` 的量法验收**（`Tests/BalloonCoreTests/ProductionReproTests.swift:1183`，量法 `holdSideForce` `:1081`、`turnsAndFoldHeights` `:1061`）：对七形状、按压与拉扯、270 N，折高 < 0.5 mm。临时把该测试的力改为 270 N、形状扩到七个，在 tmp 里跑，不要提交这个临时改动：
   ```bash
   BALLOON_SWIFTPM_SCRATCH_PATH=$T/testbase BALLOON_TEST_JOBS=3 SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk \
     scripts/dev/run_release_tests.sh --filter 'ProductionReproTests'
   ```
4. **打开前的闸门**（只有打算建议默认开时）：`PROBE=<p> scripts/dev/gates/feelknobs.sh "" "holdchamber=1"` 必须仍是 `rebound heights 37.1,18.5,15.6,13.0 mm`、`lag mean 19.2 ...`；`scripts/dev/gates/vscore.sh` 开与关对比，可见尖刺帧数与峰值不高于基线；关时 ident-g ALL IDENTICAL。默认值是否改由用户决定。

## 6. 踩过的坑

- **气嘴区 ≠ 颈。** Round 的气嘴区只有 6 个顶点；颈在主腔区域里。只排除气嘴区等于没排除（p-opt1）。
- **`localNeckRestLengths` 也不是颈。** 它覆盖大半个外环（Round 126/166），用它做掩码会把凹坑弄没（p-opt2）。
- **只看按住加速度会误判。** p-opt1 把按住平移降到接近 0，但场只是从附着阶段搬到了力空间，颈上仍有；要看颈顶点在各阶段的位移。
- **力有斜坡**（`surfaceForceRampSeconds`）：前几帧力未满，stage dump 的数值要按帧看。
- **reqj 的顶点均值不是好参照**：颈部顶点密，顶点均值偏向颈；`knot_dx/dy` 只作方向参考。
- **负载高**：本机负载约 240 时探针构建 4–15 分钟，测试构建更久。先构建、再并行跑 reqj（单组约 15 s）。
- 探针的场景名 `press<N>`/`pull<N>` 直接解析牛顿数，可跑 1000、2500 这类非产品力做「相同凹坑」对照。

## 7. 禁止事项

- 不写分族代码：七个形状一套算法，不按形状名、资产名分支。
- 不加人工力：不加「把结口往回拉」「扶正颈部」之类没有物理来源的力；反作用只能是按压本身的反作用重新分配。
- 不改 1.2.2 手感：回弹 37.1 / 18.5 / 15.6 / 13.0 mm、拖拽滞后 19.2 mm 必须不变（feelknobs）。
- 不改默认值：按压力 30 N、范围 0–50 N、手质量 0.3 kg 都不动；新行为一律放在默认关的静态选项后面，关时 ident-g 必须 ALL IDENTICAL。
- 不推送、不切换或变基其他分支，不碰主工作树和其他线程的 worktree，不改 `HANDOFF-PROGRESS.md` 与 `docs/requirements`（主线程负责）；不启动 App、不跑 balloonctl、不写 `~/Library`；不碰 BalloonBox 的文件与进程。
- 测试数据放 tmp（`$TMPDIR/balloonspace-claude/<线程>`），不提交。
