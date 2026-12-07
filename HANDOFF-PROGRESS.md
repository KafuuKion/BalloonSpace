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
- **运行状态**（12-07 09:44）：用户 09:04 回来，原话「已得到最终许可，请继续主线+低成本subagent持续推进，逐步记录进展、推送、清理，优先做有价值的工作」。
  - **2026-12-07 11:44 起暂停**：用户原话「额度出现问题，请尽快在安全节点收尾」。唤醒任务 66508b33 已删除，没有运行中的构建、测试或子代理，工作树干净。等用户回来再继续，不要自行重开唤醒。
  - 「最终许可」不含合入 `main`、签名或改默认值。
  - `claude/2d-wetrigid`、`claude/2d-layerentry2` 都已合入；没有待审核的旁支（只作记录的分支见接手指引 7.2）。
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
- 2026-12-07 09:44：**柔软度 0 的三个每帧拒帧缺陷都已修并合入**（湿 69e40b6e 起 4 个摘取，干 6dcfc9cd）。
  - 湿：wetrigid 分支原样摘取（刚性模式不冻结湿腔）。
  - 干 Treble：冻结面积超出姿态的边长上限域、或姿态没有域时，改在该姿态的 bulk demand 上取冻结面积（`BodyGasReference.rigidState`），面积保持冻结。先试的「把面积夹进域内」是死路：刚性 Treble 在 178 帧内缩到放空面积。
  - 放空的球：无气的腔在刚性开始时不冻结，有气后的第一个帧首才冻结。
  - 证据：ident-g `p-e3639d5f` 对 `p-dryfix2` **ALL IDENTICAL**，基线侧常数也对；`WetRigidTests|RigidFrameEndTests` 12 项全过，无已知问题；6 族干球刚性指纹不变。`RigidFrameEndTests` 的注入改为非正冻结面积（旧注入按设计不再拒帧）。
  - 另记（95960fa5）：待办第 6、10 项读码完毕，新增待决定页第 10、11 项两个问题。
  - 详情：`docs/handoff/threads/wetrigid.md` 文末；接手指引 7.1、7.3、11.2 已更新。
- 2026-12-07 09:52：**layerentry2 合入**（`67b6e215 1714296a 62d3e189 849ae0d7` → `db24b83f 2d6a45a4 8697b790 9d0d5420`）。
  - 只有测试诊断、`layerentry.md` 第 2 至 6 步结果与 `data/investigations/layerentry2-20261207/` 的小脚本和汇总，Sources 不变，所以不跑 ident-g。
  - `RetreatLayerEntryBoundTests` 通过，已知问题 1 个（模式 2 的 47.4 mm，原因已查明，不是修复对象）。
  - 结论不变：`retreatLayerEntryBound` 两种模式都不宜改默认（释放窗口内尖刺帧与自交增多）；模式 2 的两个候选修法待定，wsweep 未跑。
- 2026-12-07 10:22：**neckspike 第 5 步完成**：修缺陷后，候选 `bendlim=120,bendlimover=0,bendlimscope=2` 的闸门全部重跑（探针 p-dryfix2，约 27 分钟）。
  - 默认侧沿用 AU 的汇总，因为 ident-g 常数相同；侧压接缝基线在同一探针上重跑，与 AU 记录完全相同。
  - 手感不变。外凸尖刺帧 1849 → 482（修前 495），峰值 9.7 → 7.7 px（修前 6.2），内凹帧 611 → 219（修前 441）。
  - rpop 无弹出；仍是同一例被恢复的拒帧。wsweep 840 例无拒帧，外凸帧 5209 → 4553，但几类甩窗的峰值升高。
  - **Heart 侧压接缝 1.70 → 1.82 mm**（修前 1.69；逐例均值的平均持平），判据按样本加权均值不过；gdonut 1.87 → 1.86 mm。
  - 建议不变：保持默认关，先上屏看。数字写进待决定页第 7 项；汇总与脚本在 `data/investigations/neckspike-step5-20261207/`。第 6 步（未确认的问题）未做。
- 2026-12-07 10:50：**待办第 1 项（Rabbit-Cookie 空气按压时颈壁滚出）诊断完成，未修**。
  - 复现：照 K 的按压路线写了临时诊断测试，按求解阶段拆分沿地面的位移，测试与输出存到 `data/investigations/rcneckroll-20261207/`，没有放进测试目录。
  - 机理：颈壁 v209–v222 属于 body 区域。窗把本体压到 80 % 时，body 的均匀面积 pass 沿法向外推；平躺在地面上的颈壁，最外端的法向沿着地面，于是被推着侧滑，惯性带着继续走。颈壁「越过结口」从第 300 帧的 −3.8 mm 增长到第 370 帧的 10.6 mm。
  - 墙隙 pass 无关：关掉后逐帧相同。中途一个按斜轴统计的假线索已在 README 里说明。
  - 按第 10 节时间盒停在诊断。修法属于改默认物理的面积 pass 一类，前几个线程的同类尝试都没采用；建议先上屏看。
- 2026-12-07 11:08：**待办第 2 项前半（Treble 慢速退避返回后的尖刺）已定位，未修**。
  - 复现：慢速 cover 组（探针源码 = 1fdba67c 加本次探针改动），单例 Treble、cover、向右、无重力、D 0.4。第 206 帧回到 normal 层，第 213 帧内孔出现 12 px 的针。
  - 机理：针只在画出的轮廓里，离最近的内孔物理顶点约 30 mm，针尖正好在窗口左边界上。来源是 `BalloonMeshBuffers.build` 的 legacy 窗口外投影（App 同一条路）。限速入场期间，物理把窗内顶点推向各自最近的允许出口边，每帧只走限速那么多；显示一步推完，邻居被推向不同的边，轮廓被撕开。
  - 验证：探针新增 `BS_RP_NOPROJ=1`（画轮廓时不投影）。这一例可见 2 帧、边缘 9 帧 → 0；物理列逐字相同。56 例 3898 个可见帧里投影只占 5 帧，全在 Treble 无重力，含待办页说的「约 9.5 mm」（向左、D 0.4，第 213–214 帧）。关掉投影后没有新增尖刺帧。
  - 修法改的是 App 的画法，列为待决定页第 12 项（甲：返回期间不投影；乙：同一圈统一一条边；丙：维持）。建议先上屏看。
  - 探针 `RetreatPop.swift`：`BS_RP_STAGES` 可带用例名与要盯的顶点。脚本与结果在 `data/investigations/retreatneedle-20261207/`。后半（coverstop 低尖刺）未查。
- 2026-12-07 11:35：**待办第 9 项第 3 条：关掉「静止气球休眠」时松弛的球蠕动，加默认关的选项 `quietCountWithoutSleep`**。
  - 先核对：AX（pilenap）只管大堆入睡抖动，第 9 项三条都不覆盖。
  - 复现（新测试 `SlackCreepSleepOffTests`，今天的默认值）：
    - 休眠关：全放空再吹两口后，6 s 漂移 Round 9.58、Heart 10.65、Donut 10.47、Bunny 6.92 mm（1.15–1.78 mm/s）；连放六次气 0.41–2.65 mm。
    - 休眠开：全部入睡、不动。
    - 原因：模式 3 靠休眠的静止计数（`sleepQuietSeconds`）认静止的球，休眠关时计数不跑。
  - 选项（关，旋钮 `quietnosleep=1`）：休眠关时也计数，但不入睡。开后，休眠关的运行在休眠开第一次入睡之前逐帧哈希相同；之后漂移 0.00–0.01 mm，8 例全过。
  - 闸门：ident-g 关 ALL IDENTICAL。开（`quietnosleep=1`）：顶点哈希都等于常数，输出文件全同；stdout 只多一行 `knobs:`，ident-g 因此报 DIFF。ident-g 的场景都开着休眠，开关本来就不该起作用。另外 many* 的 checkpoint 哈希在同一基线探针两次运行之间也不同，ident-g 不比它。基线探针 p-dryfix2，新探针 p-quietns。
  - 默认值列为待决定页第 13 项，建议开。第 9 项第 1、2 条（欠充体挤压退避、Donut 水＋气滚动）未做。
- 2026-12-07 11:44：**按用户要求暂停**（「额度出现问题，请尽快在安全节点收尾」）。
  - 停在安全节点：最后的工作提交 498af032 已推送，没有进行中的构建、测试或子代理；30 分钟唤醒 66508b33 已删除。
  - tmp 只留 `$TMPDIR/balloonspace-claude/main/` 下的 testbase 构建缓存，以及冻结探针 p-dryfix2、p-quietns（各约 11 MB，可再生）。
  - 下次接着做：待办第 9 项第 1、2 条，第 2 项后半（coverstop 低尖刺）。待用户决定的新增项：待决定页第 12、13 项。
