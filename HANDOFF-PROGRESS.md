# BalloonSpace 2D｜接手进展（Claude）

本页是 `claude/2d-continuation` 的进度入口。上半部分是现状摘要，只改发生变化的事实；下半部分按时间追加新条目，最新的在最下面。

**旧条目在哪里**：2026-12-02 至 12-07 的全部条目已在 2026-12-07 原样移到 [docs/handoff/2d-progress-log-20261202-20261207.md](docs/handoff/2d-progress-log-20261202-20261207.md)，字节不变，可用 `git log --follow` 追溯。

- 其他文件里写的「HANDOFF xx:xx 条」「HANDOFF-PROGRESS.md 某日条目」都指那个文件。
- 查法：`grep -n '^- 2026-12-06 21:33' docs/handoff/2d-progress-log-20261202-20261207.md`。
- 那个文件约 19 万字，不要整篇读。

## 现状（2026-12-07）

- **分支与发布**：只在 `claude/2d-continuation` 上提交与推送。没有合入 `main`，没有签名、公证或发布，这些都要等用户授权。
- **里程碑**：标签 `2d-milestone-20261206`。发布说明 [docs/releases/2d-milestone-20261206.md](docs/releases/2d-milestone-20261206.md) 已冻结，只收勘误。
- **里程碑后合入的选项**：全部默认关，关时逐位不变。清单见 [接手指引](docs/handoff/takeover-guide.md) 第 7.1 节。
- **待用户决定的默认值**：[docs/reviews/pending-decisions-20261206.md](docs/reviews/pending-decisions-20261206.md)。
- **无需用户即可做的待办**（按价值排序）：[docs/reviews/backlog-20261206.md](docs/reviews/backlog-20261206.md)。
- **运行状态**（12-07 01:33，用户要求收尾后暂停）：没有正在运行的线程、子代理、构建或定时任务；工作树只剩主树，本会话的 tmp 已清空。**等用户回来再继续，不要自行恢复 30 分钟唤醒。**两个未合入、待审核的旁支：`claude/2d-wetrigid`、`claude/2d-layerentry2`（见接手指引 7.2）。
- **旧 tmp 输出**：结论与小脚本在 [data/investigations/tmp-salvage-20261207/](data/investigations/tmp-salvage-20261207/README.md)，tmp 本身已删。

## 接手顺序

1. [docs/handoff/takeover-guide.md](docs/handoff/takeover-guide.md)：硬规则、照抄的命令、流程，以及逐项建议与死路。
2. [docs/requirements/confirmed-current.md](docs/requirements/confirmed-current.md) 开头：用户 2026-12-03 至 12-07 的裁决原话。
3. 上面的待决定页与待办页，以及 `docs/handoff/threads/*.md`（各工作线程的接手说明）。

## 写法

- 每完成一块：提交，在本页末尾追加一条 `- YYYY-MM-DD HH:MM：**摘要**。……`，然后推送。时间用本地时间（+08），取自 `date '+%Y-%m-%d %H:%M'`。
- 现状段只改发生变化的事实，不往里堆历史。

## 条目（2026-12-07 起）

- 2026-12-07 00:20：**全项目文档清洗完成**（基准 0b044ede，到 8b760edb 共 9 个提交，每个可单独 revert）。
  - 旧日志原样移出 HANDOFF。
  - AGENTS 重排，原文按字节存档。
  - 被取代的需求原地加注，12-05 至 12-07 裁决原话补进需求。
  - 历史设计文档加状态注，新增 `docs/handoff/README.md`。
  - 入口与 README 的过时说法已改正；没有文件移到 `__deprecated`，因为每个都还被引用。
  - 实测：两个 Sonnet 只读入口文档答 20 个接手问题。基准 16 对、1 错（私有 API）、1 找不到、2 不完整；清洗后 20 对。
  - 报告、度量和待用户决定的 6 个问题见 [docs/reviews/prose-audit-20261207.md](docs/reviews/prose-audit-20261207.md)，度量脚本是 `scripts/dev/prose_metrics.py`。
  - `storage_check`：可用 55.6 GiB，两项 error 都是清洗前就有的（`data/build-evidence` 缺失、本地证据链接 67 条）。
- 2026-12-07 01:33：**收尾（用户要求提前收尾、停 30 分钟唤醒、等用户回来）**。
  - **neckspike 第 1 步完成**（主线 5ea364dd）：膜弯曲上限的两处审查缺陷已修。回滚快照补上 `mouthFloor*` 接触记录，新增 `MouthContactNotesRollbackTests`；范围遍历两侧都走到 `.k`。ident-g `p-neckfix` 对 `p-a3bfac88` **ALL IDENTICAL**（常数不变）。7 个套件 34 项测试通过。接手从 neckspike.md 第 5 步（候选开的闸门）开始。
  - **湿＋刚性**（旁支 `claude/2d-wetrigid` 6bb9d20f，未合入）：柔软度 0＋含水每帧拒帧已修（刚性模式不冻结湿腔），ident-g 全同。新发现两个未修的干刚性缺陷：干 Treble；放空后的球，七族都是。合入步骤见分支上的 `docs/handoff/threads/wetrigid.md`。
  - **layerentry 第 2 至 6 步**（旁支 `claude/2d-layerentry2` 849ae0d7，未合入）：模式 2 的原推测被推翻，没有改物理。模式 1、2 手感不变，入层 pop 减少，但释放窗口内尖刺帧与自交增多，两种模式都不宜改默认。小脚本与汇总从 tmp 移到分支上的 `data/investigations/layerentry2-20261207/`。
  - **清理**：两个工作树已移除（分支都在 origin），本会话 tmp 约 3.4 GB 已删（都可重建）；可用 53 GiB。30 分钟唤醒 b25b6306 已按用户要求删除。
