# neckspike 第 5 步：候选开的闸门（2026-12-07，主线程）

候选 `bendlim=120,bendlimover=0,bendlimscope=2`，探针 `p-dryfix2`（源码同主线 `6dcfc9cd`，含 neckspike 两处缺陷的修复 `5ea364dd`）。接手说明见 [docs/handoff/threads/neckspike.md](../../../docs/handoff/threads/neckspike.md) 第 5 步。

## 为什么只跑了「开」

- 默认路径与 AU 的基线 `2db9faf2` 逐位相同：ident-g 常数一致（many3 `94115aa5c70af7a6` 等）。
- 所以「关」一侧沿用 AU 留下的汇总：`../tmp-salvage-20261207/files/neckspike/gates/`。
- 侧压接缝例外：基线在同一探针上重跑了（`seam-base.txt`），与 AU 的记录完全相同。

## 文件

| 文件 | 内容 |
|---|---|
| `neck5.sh` | 整条闸门链（feel、vscore、rpop、wsweep、接缝），约 27 分钟 |
| `feel.txt` | 手感，默认与候选 |
| `vcmp-on.txt`、`vcmp-base-fin-now.txt` | 尖刺普查；三列：基线 / AU 修缺陷前的候选（fin）/ 现在 |
| `rpop-on.summ.txt` | 退避返回矩阵 |
| `wsweep-on.summ.txt`、`wsweep-base-fin-now.txt` | 快速扫窗矩阵，三列对照 |
| `seam-on.txt`、`seam-base.txt` | 侧压接缝（Heart、gdonut 各 15 例） |
| `neck5cmp.py`、`wscmp.py` | 对照脚本 |

大体积输出（轮廓、逐帧 CSV）在 tmp，未保留；用 `neck5.sh` 可重跑。

## 结果（基线 → 修缺陷前的候选 → 现在）

- **手感**：三者相同。回弹 37.1/18.5/15.6/13.0 mm；拖拽滞后均值 19.2 mm、最大 28.7 mm；过冲 67.9 mm；落地压缩 27.9 mm。
- **尖刺普查**（7 场景 × 7 族）：
  - 外凸帧 1849 → 495 → 482。
  - 外凸峰值 9.7 → 6.2 → 7.7 px。现在的峰值来自 Treble wrest（83 帧）。
  - 内凹帧 611 → 441 → 219；峰值三者都是 12.0 px（Heart hsqz，候选在那里不起作用）。
  - 与修前不同的行都在 wrest/wrestn 场景，另有 Heart cycle 一行。
- **rpop**：
  - 三者都是 pops 0、failed 0、drops 0。
  - throws 0 → 1 → 1：被恢复的那一例仍是 Rabbit-Cookie cover r g0 D0.4 f210。
  - push 自交 0 → 2 → 1；push 尖刺帧 0 → 2（4.1 px）→ 3（3.8 px）。
- **wsweep**（840 例）：
  - 拒帧、恢复、丢帧、失败三者都是 0。
  - 外凸帧 5209 → 4609 → 4553，内凹帧 924 → 935 → 930，峰值都是封顶的 12 px；自交 326 → 276 → 289。
  - 有几行峰值比基线高，例如 flick full 0.1 外凸 8.2 → 12.0 px，flick full 0.05 内凹 2.1 → 6.3 px。
- **侧压接缝**：
  - Heart 的按样本加权均值 1.70 → 1.69 → **1.82 mm**；逐例均值的平均 1.74 → 1.73；最坏单例最大基线 16.6、现在 18.1 mm（修前未记录）；最坏跳变 34 → 26 → 34 mm。
  - gdonut 1.87 → 1.75 → 1.86 mm；最坏单例最大 19.7 → 20.9 → 19.8 mm。
