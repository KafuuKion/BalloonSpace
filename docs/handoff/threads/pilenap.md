# 线程 AX：大堆不全入睡 `sleepJitterBand`

由主线程按线程 AX 的 22:36 报告整理。AX 在 22:40 被停；随后主线程停掉了它遗留的「只开 band」对照运行（`r/births4`，`births4.txt` 为空）。

## 目标与需求

- 问题：10、20 个球的大堆在 60 s 后不全入睡。入睡只省电，对用户可见的影响小；takeover-guide.md 11.6 的建议是：没有明确新思路就不要继续。
- 当前默认下的基线（出生后 60 s、6 种布局、整堆完全入睡才算）：N9 6/6，N10 5/6，N20 2/6，合计 **13/18**。
- 为什么没睡的球一直醒着：不是没沉降，而是稳定的局部循环。AX 查到四类：
  - (a) Jacobi 摩擦过冲：Rabbit-Cookie v59/60 的边被 8 行 Treble 共用，每子步 ±500 mm/s，周期 2。`bfavg=9` 消除它。
  - (b) 假的深对：N10 L5 的 Treble/Round。`deepover=2` 消除它。
  - (c) 互锁的 Notes/Rabbit-Cookie 颈部顶点，每子步 ±4–6 mm。
  - (d) 结区的相互拉扯：边、形状、附着与后期接触各 pass 互相对抗，净 ±5 mm/s，帧级 0.2–0.33 mm，全部在静止锚点 0.45 mm 之内。
- 本分支的选项只针对 (d)；(a)(b) 用已在主线上的旋钮 `bfavg=9`、`deepover=2`（探针 `main.swift` 里都有）。

## 提交与状态

- 分支 `claude/2d-pilenap`，工作树 `data/worktrees/pilenap`，基于 `16275c2a`。分支领先 `claude/2d-continuation` 一个提交。
- 提交 `739aa43d`：`PhysicsWorld.sleepJitterBand`（默认 0 = 关，探针旋钮 `sleepband`，单位 mm）。改动两个文件，共 +20/−2 行：`Sources/BalloonCore/PhysicsWorld.swift`、`scripts/dev/sidepress-probe/main.swift`。**没有新测试**，也没有为它写任何单元测试。
- AX 对关时的实测：ident-g 对 `16275c2a`：`ALL IDENTICAL`（`$TMPDIR/balloonspace-claude/pilenap/gates/ident-band1.txt`，22:30，用的探针 `frozen/p-band1`；它是否与 22:33 的提交逐字同源 **待测**）。
- **AX 留下的未提交改动**（3 个文件，+20/−2）已由主线程原样提交为分支上的 `d8d43f0e`（22:55，标为 WIP，分支已推到 origin；工作树已移除），**不属于候选集，不要连带合入**：
  - `ContactSolver.swift`、`PhysicsWorld.swift`：新选项 `ContactSolver.contactConcaveCornerRowsAwayFromWindows`（探针旋钮 `cornerwin`）：开 `cornerrows` 时，上一帧有窗口接触过的球不加第二行。动机：`cornerrows` 在 Heart 侧压接缝上有代价（见下「接缝闸门」）。
  - 构建 `frozen/p-cw1` 存在，但 `build-cw.log` 末行为 `EXIT 143`、停在 `[5 / 9] BalloonCore`（构建被杀）。**这份改动没有任何测量结果，是否能编译、是否有效、关时是否逐位不变：均未知。**
  - `main.swift` 的改动还把已提交的 `sleepband` 那一行改成了 `case "sleepband":PhysicsWorld…`（冒号后缺空格）。无害，但不要照抄。
- 候选默认集：`bfavg=9,deepover=2,sleepband=0.5`。**没有任何选项是默认开的。**

## 设计

选项 `PhysicsWorld.sleepJitterBand`（Double，m；默认 0）。位置：空闲睡眠判定（`PhysicsWorld.swift`，`sleepMaxSpeed` 附近，约 5047 行起）。

- 原规则：一帧里最大位移 `moved ≤ sleepMaxSpeed × delta`（`sleepMaxSpeed = 0.010` m/s）才算「静」；静的期间每个顶点离「静止锚点」（`sleepQuietAnchor`，静止段开始时的姿态）不超过 `sleepMaxDrift`（0.002 m），否则重新计时。
- 新规则（band > 0 时）：已经有锚点的球，若某帧里有顶点超速（`fast`），只要**每个顶点仍在锚点的 `min(band, sleepMaxDrift)` 之内**，这一帧仍算静。其他条件（环境未变、气量不变、`sleepEligible`）不变。
- 真实的运动，哪怕很慢，会离开带；可见的周期 2 循环（每帧 1–2 mm）也会离开带，所以不会让真的在动的球睡着。AX 的取值 0.5 mm 比观测到的 0.43–0.45 mm 稍大。

## 为什么关时逐位不变

- `band = sleepJitterBand`；关时 `band > 0` 为假，`banded` 恒为 false。
- `still` 的新式 `(!fast || banded)` 在 `banded == false` 时等于 `!fast`，即原来的 `moved <= sleepMaxSpeed × delta`。
- 漂移上限 `limit` 在 `banded == false` 时就是 `sleepMaxDrift`，与原来一致。
- 以上是读提交差异的推理，**必须用 ident-g 证实**。AX 已跑过一次（见上，对 `16275c2a`）。

## 实测数字（全部来自 `$TMPDIR/balloonspace-claude/pilenap/`，我只读了文件，没有重跑）

### 入睡（`r/*.txt`，60 s、每组 N9/N10/N20 各 6 种布局；每格为已睡球数/最大顶点速度 mm/s）

| 旋钮 | N9 | N10 | N20 | 合计 | 文件 |
|---|---|---|---|---|---|
| 无（基线） | 6/6 | 5/6 | 2/6 | 13/18 | `r/base.txt` |
| `deepover=2` | 6/6 | 5/6 | 0/6 | 11/18 | `r/births1.txt` |
| `bfavg=9,cornerrows=1,deepover=2` | 6/6 | 5/6 | 5/6 | 16/18 | `r/births1.txt` |
| `bfavg=9,deepover=2` | 6/6 | 4/6 | 3/6 | 13/18 | `r/births2.txt` |
| **`bfavg=9,deepover=2,sleepband=0.5`** | 6/6 | 5/6 | 6/6 | **17/18** | `r/births3.txt` |

- 各行的 N9/N10/N20 拆分是我按文件里每个布局是否 `all-asleep` 数出来的；合计 13、11、16、13、17 与 AX 报告的相符。
- 17/18 里唯一没睡的是 **N10 L0**：两个 Heart，Heart v99/v197，每帧 0.5–0.65 mm，周期 2；`births3.txt` 记最大顶点速度 38.86 mm/s。这是 Heart 的尖点（cusp）接触，AX 正在追，**未查清**。
- 手感（`gates/feel.txt`）：无旋钮、只开 `sleepband=0.5`、`bfavg=9,deepover=2,sleepband=0.5` 三者均为 `37.1,18.5,15.6,13.0` mm、滞后均值 19.2 / 最大 28.7 mm、过冲 67.9 mm、压缩 27.9 mm，完全相同。
- 「只开 band」的入睡对照（`r/births4`）被停，**无结果**。`sleepband` 单用的入睡效果 **未知**。

### 接缝闸门（侧压：heart 与 gdonut-press，gap 0.6–0.8 × 速度 0.3/0.4/0.5，共 15 次/场景；加权均值 mm）

| 旋钮 | heart | gdonut | 质心跳 > 10 pt 的次数（最大 mm）| 文件 |
|---|---|---|---|---|
| 关 | 1.70 | 1.87 | heart 1 次（34）、gdonut 0（22）| `sg/off.txt` |
| `bfavg=9,cornerrows=1,deepover=2` | 1.72 | 1.80 | heart 2 次（34）、gdonut 0（22）| `sg/m9crdov2.txt` |
| `bfavg=9,deepover=2,sleepband=0.5` | 1.62 | 1.81 | heart 0 次（19）、gdonut 0（22）| `sg/m9dov2b5.txt` |

- AX 的 22:36 报告里说候选集的接缝闸门「还要跑」，但 `sg/m9dov2b5.txt` 的修改时间是 22:37，即报告之后才写出。它应当就是候选集的接缝结果，**但我没有核对原始日志（`sg/sg-m9dov2b5/`）**，接手时要重算或至少抽查。
- AX 的另一条观察（来自未提交代码里的注释）：`cornerrows` 使 Heart gap 0.6、速度 0.4 的一次运行出现 2 帧质心跳 > 10 pt，最大 21.7 → 32.9 mm，保持期接缝锯齿均值 2.80 → 3.42 mm。所以 `cornerrows` 被排除在候选集之外；`bfavg=9` 与 `deepover=2` 对该次运行逐位不变。
- 早期 HANDOFF 说 `deepv 2` 使 gdonut 侧压变差。`deepv`（`deepPairCancelsApproach`）与 `deepover`（`deepPairNeedsOverlap`）是**不同**的选项；上表第三行已含 `deepover=2`，gdonut 1.81 不高于关时 1.87。

## 接手步骤（按顺序，每步不过就停）

`P=$TMPDIR/balloonspace-claude/pilenap`；`G=~/Documents/Dev/BalloonSpace/scripts/dev/gates`。`tools/` 里三个脚本把路径写死到 `data/worktrees/pilenap` 与 `$P`。该工作树已于 22:55 移除：用前把脚本里的 `data/worktrees/pilenap` 改成仓库根目录（主线已含 `sleepband` 旋钮）。不要为此重建工作树，因为分支头 `d8d43f0e` 带着未构建的 `cornerwin` 草稿。

1. **读已有结果**（不用算力）：`cat $P/r/base.txt $P/r/births3.txt $P/sg/off.txt $P/sg/m9dov2b5.txt`，核对上面的表。
   - 通过：数字与表一致。不一致以文件为准并更正本说明。
2. **合入（已完成，22:50 更正）**：主线程已把 `739aa43d` 摘取到 `claude/2d-continuation`，主线提交为 `f148c055`，无冲突、编译通过；合入后的 ident-g 结果见 HANDOFF-PROGRESS.md 当日最后一条（若那里已是 ALL IDENTICAL，第 3 步可跳过）。工作树里未提交的 `cornerwin` 改动**没有**带进来，也不要带。
3. **逐位不变**：构建并冻结新探针，`bash $G/ident-g.sh <标签> <最近基线探针> <新探针>`。
   - 通过：`ALL IDENTICAL`。不通过：按流程 A 第 4 步撤销，不推送。
4. **定向测试**：没有新测试。能碰到睡眠状态的测试文件有 `Tests/BalloonCoreTests/StoredVelocityTests.swift`、`WaterPuffReproTests.swift`、`ProductionReproTests.swift`（`grep` 到 `sleepMaxSpeed` 等字眼）。套件名要先 `grep -n '@Suite' <文件>` 取，再 `--filter`。
   - 通过：被筛中的套件全部 `passed`。
5. **手感**：`PROBE=<新探针> bash $G/feelknobs.sh "" "bfavg=9,deepover=2,sleepband=0.5"`。
   - 通过：`37.1,18.5,15.6,13.0` / `19.2` / `27.9`，一位不差。
6. **入睡复现**（耗时：18 个 60 s 运行并行，墙钟 **待测**）：
   ```bash
   bash $P/tools/pilen.sh <新探针> $P/r/rerun1 "9 10 20" "0 1 2 3 4 5" base=- m9dov2b5=bfavg=9,deepover=2,sleepband=0.5
   ```
   - 通过：基线行 `all-asleep` 为 6/5/2，候选行 6/5/6（允许 N10 L0 醒着，即 17/18）。若基线行不是 13/18，说明探针基线已变，先查为什么，**不要**照旧结论往下走。
   - 注：`pilen.sh` 的 `<out>` 目录会被写入，选一个新目录。
7. **接缝闸门**（30 次运行，每 4 个并行）：
   ```bash
   PROBE=<新探针> bash $P/tools/seamgrid.sh off ""            # 基线，应与 sg/off.txt 一致（heart 1.70, gdonut 1.87）
   PROBE=<新探针> bash $P/tools/seamgrid.sh cand "bfavg=9,deepover=2,sleepband=0.5"
   ```
   - 通过：候选的 heart、gdonut 加权均值都不高于基线；质心跳 > 10 pt 的次数不多于基线、最大跳不大于基线。
   - 注意：`seamgrid.sh` 会先 `rm -rf` 它的输出目录 `$P/sg/sg-<标签>`，**标签不要用 `off`、`m9crdov2`、`m9dov2b5`**，否则覆盖 AX 的旧结果。
8. **尖刺普查、rpop、wsweep**（AX 都没跑）：命令与判据见 takeover-guide.md 第 3、5 节：
   - `vscore.sh` 开/关各一次，再 `vcmp.py`；
   - `matrix.sh rpop` 与 `matrix.sh wsweep` 开/关各一次，再 `rpop-summ.py`、`wsweep-summ.py`；
   - 旋钮用 `bfavg=9,deepover=2,sleepband=0.5`。
   - 通过（流程 B）：可见尖刺帧数不多于关时、峰值不高于关时；rpop 两边都 `pops 0, failed 0, drops 0, throws 0`，jerk ≥ 60 与面积 < 0.7 的例数不多于关时；wsweep 拒帧数不多于关时。
   - `deepover=2` 与 `bfavg=9` 会影响窗口接触后的球对，所以 rpop/wsweep 是必须的，不要因为「只是睡眠」而省。
9. **交用户**：全部通过才建议；价值低（入睡只省电）。待决定页目前没有对应项；全部通过时新开一项，写明数字和「价值低」；有任何一项变差就只在 HANDOFF 记录，不打扰用户。**不要自己改默认。**

## 已知的行为与风险

- 带内判定会让「在带内慢慢往复」的球睡着；带宽 0.5 mm 与 `sleepMaxDrift` 的 `min` 保证不超过原来的 2 mm 漂移上限。若真实的慢运动恰好在带内往复，它会提前睡，**待测**（没有专门的场景）。
- 17/18 剩下的 N10 L0 是 Heart 尖点的亚可见循环（每帧 0.5–0.65 mm，周期 2）。AX 没追完。按 takeover-guide.md 第 10 节的时间盒，**不要**为它再试第 4 个方案；N20 L5 之类的 12 mm/s 以下残留属亚可见。
- 已试过不行（takeover-guide.md 11.6）：单用摩擦模式 9 不增加入睡；`deepv 2` 增加入睡但 gdonut 侧压变差。本线程新增的证据：`cornerrows` 把 N20 从 3/6 提到 5/6，但 Heart 接缝多出 2 帧大跳（见上）。
- **不要做的事**：
  - 不要把 `cornerrows` 放进候选集；不要合入未提交的 `cornerwin`，它没有测过。
  - 不要为了让 N10 L0 入睡而加大带宽；带宽加大会让真运动睡着。
  - 不要因为入睡率上升就跳过 rpop 与 wsweep。
  - 不要自己改默认；价值低，只有全部闸门干净才向用户推荐。
