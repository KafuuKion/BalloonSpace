# 线程 AW：半高窗口与一帧跳入的窗口 `closingWallPinchEscape`（R15）

由主线程按线程 AW 的 22:37 报告整理。AW 在 22:40 为省配额被停，当时门控脚本 `gates-e1.sh` 仍在跑；它 22:51 跑完，结果见下「闸门结果」。

## 目标与需求

- 用户需求 R15：退避不许突然把球抛出去、也不许把球压扁。〔注 2026-12-12：窗口深挤压后快速移开时用户接受突然弹起，按`docs/requirements/confirmed-current.md`最新条目执行。〕
- `closingWallPinch`（`wallpinch=2`）在窗口把球压向屏墙时提早退避。线程 AW 在 wsweep 边缘矩阵上量到它有两处缺口：
  1. **一帧跳入的窗口**：窗口在一次采样里从球旁边跳到球身里，此时还没有接触记录，`closingWallPinch` 记 `wp-nocontact`，该帧的子步把球压扁。例：Rabbit-Cookie g1 X2.05 0.4 m/帧，f10 面积 0.622。
  2. **半高窗口**：只压住球一部分的窗口通不过「中间一半」跨度检查（`wp-span`）。窗口带着球走（最快 1 m/帧），把球抬上圆角，再从窗口顶上抛出去。
- 是否把 `closingWallPinch`（连同本选项）改默认开，**是用户的决定**，见 `docs/reviews/pending-decisions-20261206.md` 第 1 项。该页第 2 项（`recoveryRetreatEasesOutAfterPasses`）说它兜住第 1 项抓不到的「半高窗口、一帧跳 0.4 m 的窗口」；两者合用的数字 **未测**。

## 提交与状态

- 分支 `claude/2d-halfwin`，工作树 `data/worktrees/halfwin`，基于 `16275c2a`。分支领先 `claude/2d-continuation` 一个提交。
- 提交 `6a9e55d8`：`PhysicsWorld.closingWallPinchEscape`（Int，0 = 关，默认关；探针旋钮 `wpescape`）。只在 `closingWallPinch` 开着时起作用。改动两个文件，共 +44/−7 行：`Sources/BalloonCore/PhysicsWorld.swift`（几乎全部）、`scripts/dev/sidepress-probe/main.swift`（+1 行）。
- **AW 留下的未提交测试改动**（只有一个文件 `Tests/BalloonCoreTests/ClosingWallPinchTests.swift`）已由主线程原样提交为分支上的 `cf9bcd42`（22:55）：
  - 辅助函数 `run(...)` 推广：新增参数 `escape`（默认 0）、`step`（窗口每帧行程，默认 0.1）、`partial`（半高窗口：从球下方 5 cm 起，高 0.05 + 0.6 × 球高）；`Response` 新增 `moveMaxHold`（窗口停稳后每帧质心位移的最大值，mm）。旧测试的调用不变。
  - 新测试 1 `halfHeightWindowRetreatsBeforeTheThrow`：Round，无重力，选项开（`mode: 2, escape: 1, step: 0.4, partial: true`）。期望 `retreatFrame >= 0`、`areaMinNormal > 0.95`、`moveMaxHold < 15`。
  - 新测试 2 `halfHeightWindowThrowsWithoutTheEscapeRule`：同场景，选项关（对照）。期望 `retreatFrame < 0`、`moveMaxHold >= 40`。
  - **两个新测试都没有出过结果**。`$TMPDIR/balloonspace-claude/halfwin/tests-e1.log` 停在编译 `[300 / 324]`（22:33 之后无输出，线程被停）。上面的阈值（0.95、15 mm、40 mm）是 AW 按场景写的，**未测**。
- 探针：`$TMPDIR/balloonspace-claude/halfwin/frozen/` 里有 `p-16275c2a`（基线）、`p-6a9e55d8` 与 `p-e1`（二者相同，对应 6a9e55d8）。

## 设计

规则对所有族相同，**不加力、不移动球**，只决定「是否退避」，退避走已有的走廊（corridor）路径及其上限。

- **(a) 一帧跳入**：普通层里，当前采样与球包围盒相交的窗口也算「接触」（原来只有上一接受帧有接触记录的窗口才算）。
- **(b) 跨度检查不过时**：球要沿运动方向的垂直方向（across）挪出 `clear`，才能越过较近的开口端。
  - `clear` 取到较近开口端的距离：上端 `hi − bodyLo`，下端 `bodyHi − lo`，取小的。
  - 一端若与其后的显示屏墙之间的距离小于球的静置宽度（`goalWidth(along: across)`），该端算「关」，不参与。两端都关或 `clear <= 0` 时仍记 `wp-span` 并跳过（与原来一致）。
  - 在用户的单帧位移上限（`settings.maxFrameDisplacement`，40 mm/帧，决策 181）下，挪出需要 `clear / maxFrameDisplacement` 帧。
  - 因此向前看的步数取 `max(模式 2 的一步, 该帧数 × 窗口每帧步长)`；若 `gap − 步数 × 步长 < 允许值` 则退避（`gap = wallAt − now − step`，与原判据同形）。
- 探针旋钮：`wallpinch=2,wpescape=1`。

### 实测数字（`wallpinch=2` → `wallpinch=2,wpescape=1`，基线探针 `p-16275c2a`）

- 边缘 X2.05，半高：弹出 > 40 mm/帧的例数 67/70 → 0；最大弹出 169 → 2.5 mm/帧；最小面积 0.507 → 1.000。
- 边缘 X2.05，整高：Rabbit-Cookie 一帧跳 0.622 → 1.000；Treble g1 0.4 的 0.604 → 1.000。
- 边缘 X1.2，半高：弹出 > 40 mm 例数 59 → 9；最大弹出 205.5 → 140.8 mm/帧；最小面积 0.177 → 0.713；抛出（throws）13 → 2。
- 默认 wsweep（840 例）：116 例变化（115 例半高 + Treble flick r 整高 g1 0.1）；变化的例现在弹出全部 ≤ 10.5 mm/帧（原来 46–117）；变化例的最小面积 0.77 → 0.93；两边都无抛出、无丢帧、无失败。840 例里弹出 > 40 的总数 634 → 520。

## 为什么关时逐位不变

- 新增变量 `escape = (closingWallPinchEscape != 0)`。关时：
  - 守卫 `!touched.isEmpty || escape` 化为原来的 `!touched.isEmpty`，`wp-nocontact` 的记数不变；
  - 窗口循环条件 `touched.contains(w.id) || (escape && …)` 化为原来的 `touched.contains(w.id)`；
  - 跨度检查不过时 `clear` 恒为 nil，走原来的 `wp-span` 记数并 `continue`；`wallAlong` 只在 `escape` 时被调用；
  - `step` 的表达式 `closingWallPinch == 2 ? now − before : 0` 没变，只是挪到了跨度检查之前。
- `closingWallPinch` 为 0 时这个函数根本不进。
- 以上是读提交差异的推理。**实测**（AW）：
  - ident-g，选项关：`ALL IDENTICAL`（`$TMPDIR/balloonspace-claude/halfwin/gates/ident-off-e1.txt`，对 `p-16275c2a`）。
  - ident-g，`BS_KNOBS=wallpinch=2`，两边都不开 escape：`ALL IDENTICAL`（`gates/ident-wp2-e1.txt`）。
  - 手感，`wallpinch=2,wpescape=1`：回弹 37.1/18.5/15.6/13.0 mm、拖拽滞后均值 19.2 mm，与关时相同（`gates/feel-e1.txt`）。

## 闸门结果（AW 的脚本 22:51 跑完，主线程 22:55 用下方比较命令读出）

全部是 `wallpinch=2`（基线，`p-16275c2a`）对 `wallpinch=2,wpescape=1`（`p-e1`）。汇总文件：`$TMPDIR/balloonspace-claude/halfwin/summary-ws.txt`、`summary-rpop.txt`、`rows-base.txt`、`rows-e1.txt`。

| 闸门 | 基线 → escape |
|---|---|
| 默认 wsweep 840 例（变化 116 例） | 弹出 > 40 mm/帧 634 → 520；变化例最大弹出 117 → 10.5 mm/帧，最小面积 0.77 → 0.93；抛出、丢帧、失败都为 0。**可见外凸帧 5209 → 5697**（变化例 273 → 761），峰值都是 12 px；内凹 924 → 905；变化例里 18 例峰值升高超过 1 px |
| 边缘集 X2.05（140 例，变化 86） | 弹出 > 40 mm 68 → 0，面积 < 0.7 29 → 0，最小面积 0.507 → 0.969；外凸 1196 → 1209，外凸峰 12 → 3.6 px；内凹 152 → 86 |
| 边缘集 X1.2（140 例，变化 69） | 弹出 > 40 mm 62 → 10，抛出 15 → 2，最小面积 0.177 → 0.713；外凸 1072 → 1126；内凹 151 → 157，内凹峰 12 → 8.8 px |
| rpop 392 例 | 两边都 pops 0、failed 0、drops 0、throws 0；释放 167 → 186（提早退避）；结束不在普通层 27 → 33。**释放窗内的可见尖刺帧：lid 0 → 198（峰 4.7 px），push 0 → 475（峰 7.7 px）** |
| 逐位不变、手感 | 见上节：选项关 ALL IDENTICAL；手感开关相同 |

- rpop 新增的尖刺按例拆开：几乎都在有重力（g1）的 push/lid 例，每族 2–6 例，峰约 2 px（Donut 132 帧、Rabbit-Cookie 103+57、Heart 99、Treble 91、Notes 72+48）。例外是 Bunny lid 4.7 px 与 Treble push 无重力 7.7 px。
- **来源未查明**。推测与 `closingWallPinch` 2 的情形同类（待决定页第 1 项）：球提早退避后安静地停在地面上，露出静置时就有的结针。这只是推测，要用 vsp 的 `events.csv`（列 `knot_mm`、`visible`）确认这些帧是否在结口、且窗口来前就有。Bunny 与 Treble 两例要单独看。
- **结论**：R15 收益大（变化例不再弹出、压扁），代价是可见尖刺帧增加。用户说过预览里的尖刺在实际渲染中都不可接受，所以本选项保持默认关，作为开关等用户上屏验收，与 `closingWallPinch` 一起决定（待决定页第 1 项）。

比较命令（只读，不会写目录；`H=$TMPDIR/balloonspace-claude/halfwin`，`G=~/Documents/Dev/BalloonSpace/scripts/dev/gates`）：

```bash
H=$TMPDIR/balloonspace-claude/halfwin; G=~/Documents/Dev/BalloonSpace/scripts/dev/gates
python3 $G/wsweep-summ.py $H/gates/ws-base-wp2        # 基线汇总
python3 $G/wsweep-summ.py $H/gates/ws-e1              # escape 汇总
python3 $H/wcmp.py $H/gates/ws-base-wp2 $H/gates/ws-e1   # 变化例、better/worse、含尖刺（vout/vpk/vin/vipk）聚合
for x in 2.05 1.2; do python3 $H/wcmp.py $H/gates/es-base-wp2-$x $H/gates/es-e1-$x; done   # 边缘集的尖刺
python3 $G/rpop-summ.py $H/gates/rp-base-wp2          # rpop 基线
```

注意：`wcmp.py` 里写死了 `wsweep-summ.py` 的路径，指向工作树 `data/worktrees/halfwin/scripts/dev/gates/`。该工作树已于 22:55 移除，用前改成 `$G/wsweep-summ.py`。`gates-e1.sh` 同理。

## 接手步骤（按顺序，每步不过就停）

1. **已有结果已读出**（见上节「闸门结果」）。若探针基线已变，才用下面的命令重比。
   - 通过判据（流程 B）：escape 开时可见尖刺帧数不多于基线、峰值不高于基线；拒帧数不多于基线。
   - 若某行变多，按场景/族拆开，写原因；**不要**为此改规则。
2. **合入（已完成，22:50 更正）**：主线程已把 `6a9e55d8` 摘取到 `claude/2d-continuation`，主线提交为 `1e9b1f42`（在 layerentry `80468a1b` 之后；`PhysicsWorld.swift` 与探针 `main.swift` 的冲突按「两边都留」解决）。合入后的 ident-g 与测试结果见 HANDOFF-PROGRESS.md 当日最后一条。下面第 3 步起都在主线上做。
3. **取回测试**：主线程 22:55 已把这份未提交的测试改动原样提交到分支上，提交 `cf9bcd42`（分支已推到 origin；从未编译）。在主线上：
   ```bash
   git cherry-pick cf9bcd42
   ```
   - 通过：无冲突。有冲突说明主线的该测试文件已变，`git cherry-pick --abort`，手工把 `run` 的新参数与两个新测试搬过来，不改物理。
4. **逐位不变**：构建并冻结新探针，按第 3 节命令跑两次 ident-g：
   - `bash $G/ident-g.sh <标签> <最近基线探针> <新探针>`；
   - `BS_KNOBS=wallpinch=2 bash $G/ident-g.sh <标签>-wp2 <最近基线探针> <新探针>`（AW 的做法见 `gates/ident-wp2-e1.txt`；`ident-g.sh` 文件头注释写明「环境里的 BS_KNOBS 同时作用于两个探针」，主线程 22:50 已读核）。
   - 通过：两次都 `ALL IDENTICAL`。不全同则按流程 A 第 4 步撤销，不推送。
5. **定向测试**：`--filter 'ClosingWallPinch|RetreatReturn|CollapsedFrameEnd|SqueezeReleaseThreshold'`（命令见第 3 节）。
   - 通过：每个被筛中的套件 `passed`，包括两个新测试。
   - 新测试 1 不过：先看 `moveMaxHold`、`areaMinNormal` 的实际值，与上面「设计」里的实测数字比。阈值是 AW 的猜测，若物理与实测数字一致，只改阈值，**不要**改物理。
   - 新测试 2 不过（关时没有抛出）：先加深场景（与窗口行程、起点有关），不要据此下结论。
6. **手感**：`PROBE=<新探针> bash $G/feelknobs.sh "" "wallpinch=2,wpescape=1"`。
   - 通过：`37.1,18.5,15.6,13.0` / 滞后 `19.2` / `27.9`，一位不差。
7. **rpop 392 例（escape 开）已跑完**（见「闸门结果」）。只有探针基线变了才按下面的命令重跑：
   ```bash
   export BS_GATE_TMP=$TMPDIR/balloonspace-claude/halfwin VISIBLE_SPIKE=$TMPDIR/balloonspace-gates/tools/visible-spike
   bash $G/matrix.sh rpop <新探针> $BS_GATE_TMP/gates/rp-e1b "wallpinch=2,wpescape=1"
   python3 $G/rpop-summ.py $BS_GATE_TMP/gates/rp-e1b
   python3 $G/rpop-summ.py $BS_GATE_TMP/gates/rp-base-wp2
   ```
   - `matrix.sh` 会先 `rm -rf` 输出目录，所以用新目录名 `rp-e1b`，不要指向 `rp-base-wp2`。约 15–25 分钟。
   - 通过（流程 B）：两边都 `pops 0, failed 0, drops 0, throws 0`；escape 开时 jerk ≥ 60 与面积 < 0.7 的例数不多于基线。
   - 基线用 `rp-base-wp2`（`p-16275c2a` + `wallpinch=2`）。若新探针与 `p-16275c2a` 之间主线有物理改动，基线要重跑。
8. **默认 wsweep 与边缘集复核**（只有第 1 步里数字缺失、或探针已换基线时才重跑）：`matrix.sh wsweep`，旋钮同上；边缘集参数见 `$H/edgespk.sh`。
9. **交用户**：把第 1、7 步的数字写进待决定页第 1 项（开发方建议里写明 escape 与 `closingWallPinch` 绑定），由用户决定。**不要自己改默认。** 用户决定开 `closingWallPinch` 后的改默认步骤见 takeover-guide.md 11.9。

## 已知的行为与风险

- **X1.2 上仍留下的情形**（不是走廊型，本规则不管）：
  - 半高窗口 0.1 m/帧：Heart 52、Donut 49、Bunny 43、Notes 42 mm/帧。窗口的圆角把球抬到窗口顶上并带着走，窗口停后球继续滑；规则正确地判定球已越过窗口端。另有 Heart 半高 g0 0.2：73 mm/帧（AW 记录）。
  - 一次跳 2.5 m：Round g1 141、Rabbit-Cookie g0 94 mm/帧。窗口落下时其后沿正好在球心。
  - Rabbit-Cookie 整高 g1 0.4：68 mm/帧，保持第 20 帧一次回弹（线程 U 一类）。
- 退避走已有的走廊路径及其上限；与 `claude/2d-layerentry`（`retreatLayerEntryBound`）、`claude/2d-l3cap` 同在改 R15，三者合用的数字 **未测**。若它们已合入，escape 的 rpop 要在合入后的探针上重跑。
- 「前看步数」用的是用户的位移上限 `maxFrameDisplacement`；这个设置若被用户改小，前看帧数变多，退避会更早。数字 **未测**。
- **不要做的事**：
  - 不要给上面「仍留下」的三类加规则去补；它们的机理各不相同（球被抬上窗顶、窗口后沿落在球心、回弹弹出），按 takeover-guide.md 第 10 节，先要有复现与数字，再各自做成默认关的选项，最多 3 个方案。
  - 不要按族或窗口速度写分支；不要加力、不要移动球。
  - 不要自己改 `closingWallPinch` 或本选项的默认。
  - 不要重建 `frozen/` 里闸门正在用的探针。
