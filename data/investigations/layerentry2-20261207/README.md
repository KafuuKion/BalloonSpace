# layerentry 第 2 至 6 步的小文件（2026-12-07 从 tmp 抢救）

线程 layerentry2 的接手说明是 [docs/handoff/threads/layerentry.md](../../../docs/handoff/threads/layerentry.md)。说明里写的 `$TMPDIR/balloonspace-claude/layerentry2/...` 已在 2026-12-07 收尾时删除，其中的小文件按原名保存在本目录：

| 文件 | 内容 |
|---|---|
| `run-gates.sh` | 第 5 至 6 步的闸门脚本，内容是接手指引第 3 节的命令，一次只跑一个重活。路径仍按 tmp 写，要用时先改脚本开头的 `T=` 与 `WT=` |
| `rpcount.py`、`rpbreak.py`、`relcmp.py`、`areafell.py` | 按 `cases.csv` 数 rpop 例、拆分释放窗口内外、对比释放、面积下降的小工具 |
| `lediag-20261207.txt` | 第 2 步按帧打印的 v̄ 与位移（`BS_LAYERENTRY_DIAG=1`）的摘录，推翻原推测的依据 |
| `ident-base-sanity.txt` | p-a3bfac88 两边的 ident-g（ALL IDENTICAL） |
| `gates-chain.log` | 闸门运行顺序与时刻、负载 |
| `gates/` | 手感（feel）、vcmp、rpop 汇总（rpsumm）与逐行表（rows），分别对应基线、模式 1、模式 2 |

没有保留的：冻结探针 `p-a3bfac88`（从 a3bfac88 重新构建即可）、测试构建缓存、vscore 与 rpop 的逐例原始输出（约 118 MB，可用 `run-gates.sh` 重跑）、完整测试日志。
