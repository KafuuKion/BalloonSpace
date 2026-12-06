# tmp 测试数据抢救（2026-12-07）

来源：`$TMPDIR/balloonspace-claude`（约 8.7 GiB，173 个顶层条目，2026-12-02..12-06）与 `$TMPDIR/balloonspace-gates`（约 33 MB）。
原因：本机可能重启或不再用于本项目，仅在 tmp 的内容会丢失。已按 AGENTS.md「tmp 下的测试数据：留下有用的结论」处理：
小文本（RESUME/NOTES、工具脚本、补丁、摘要 txt）复制到 `files/<目录名>/`（约 3.5 MB，743 个文件，无单文件超 1 MB）；其余大体积产物（CSV、.bsol、日志、PNG、冻结探针二进制、构建缓存、worktree 源码快照）未保留，均可由 HANDOFF-PROGRESS.md 里记录的命令和提交重新生成。随后 tmp 两个目录已删除（见 HANDOFF-PROGRESS.md 2026-12-07 条目）。

## 路径映射

旧路径 `$TMPDIR/balloonspace-claude/<目录>/<相对路径>` → 新路径 `data/investigations/tmp-salvage-20261207/files/<目录>/<相对路径>`（仅限被复制的小文本；未复制的文件已不存在）。
顶层单文件（`keepboth.py`、`merge-check*.txt`、`parcmp*.txt`、`p-merge.txt`、`soft0-check.txt`、`storage-check-2253.txt`、`delete-list.txt`、`edgegrid*-notes.txt`、`fadegrid-notes.txt`、`ident-merge-f148.txt`、`feel_snippet.swift`）按同样规则放在 `files/` 根下。
`$TMPDIR/balloonspace-gates`：其源码已在仓库 `scripts/dev/gates/`（common.sh、feelknobs.sh、ident-g.sh、matrix.sh、vscore.sh、rpop-summ.py、vcmp.py、wsweep-summ.py、README.md）；tmp 里只多出 `tools/visible-spike`（编译产物）与 `ident/`、`feel/` 的运行输出，可重新生成，已丢弃。

重要：指引中出现的 `$TMPDIR/balloonspace-claude/<线程>/frozen/p-<提交>`（冻结探针）已丢失；需要时从对应提交按 takeover-guide 第 3 节的命令重新构建。各线程分支都已推送，提交本身在 git 里。

## 各目录条目

线程笔记（RESUME/NOTES 已复制，HANDOFF-PROGRESS.md 与 docs/handoff/threads/*.md 有对应条目，细节以复制件为准）：

| 目录 | 内容 | 保留 |
|---|---|---|
| halfwin | 线程 AW：半高边缘窗口挤压/抛出。gates 脚本、wcmp.py、edgespk.sh、runedge.sh、gates-e1.sh、summary-ws/rpop | RESUME.md、全部脚本、summary txt |
| pilenap | 线程 AX：大堆球不入睡。tools/pilen.sh、loadab.sh；基线 r/*.txt、sg/*.txt 摘要 | RESUME.md、tools/*、r/*.txt、sg/*.txt 顶层摘要（每次运行的 log.txt 未留） |
| neckspike | 线程 AU：颈部尖刺。RC 周期 f164-165 阶段转储结论、seamgrid | RESUME.md 及 notes、工具、摘要 |
| pressknot | 线程 AV：按住时结折叠机制（质量加权整体锚点、附着阶段平移引起加速度场） | RESUME.md、all-summary.txt |
| rcjump | 线程 AT：强制退回恢复帧跳变（3 面积后、4 边后、6 兜底后各移动 118-140 mm） | RESUME.md、notes、摘要（trace/*-notes.txt 约 380 KB 未留） |
| perf3 | 线程 J：性能第 3 轮；补丁序列 order-final.diff、FDH 对照源码、RESUME 两个 session | RESUME*.md、patches/* |
| perf20b | 20 球性能微基准 | micro/、patches/、tools |
| renderlight | 线程 I：渲染光照开销。纯 Float 参考距离被否决（最大 71/255），并行准备为逐位一致 | NOTES.txt、bench/*.swift |
| waterfix | 线程 K：水加入检查、局部折叠、gasAreaMouthRigid（关）。RC 气压针的未解缺陷（A 侧颈壁沿地面滚出结 16-19 mm） | NOTES.md、RESUME.md、final/*、其余小文本 |
| waterpuff | 水喷诊断，prototype-sources.diff | NOTES.md、diff |
| watersleep | 线程 R：水球不入睡（crushhold、lss、ssf=3） | RESUME.md |
| wetsettle | 线程 P：含水球在地面静止（ssf、HeldWallContact） | RESUME.md 及小文本 |
| membranevel | 线程 T：膜存储速度「幽灵」（round 9.65 vs 0.38 mm/s，treble 14.4 vs 0.28） | RESUME.md、诊断测试源码 |
| mass | 线程 M：质量分布/落地（kvtau 被否决，gmblend 保留） | RESUME.md、tools |
| crushentry | 线程 V：晚退回，closingWallPinch 0/1/2 | RESUME.md、小文本 |
| retreatpop | 线程 U：退回后弹出，rpop 探针模式 | RESUME.md、tools |
| presssweep | 按压力默认值/范围扫描；结论：vertex 平均质心比最宽点低 ~115 mm，旧扫描深度测的是颈侧 | RESUME.md、notes.txt、扫描脚本 |
| windowsweep | 线程 S：windowSweepCarry 默认 1 | RESUME.md（scan 大文件未留） |
| restore20 | 线程 X：屏幕上「2 of 20 restored」实为未恢复（resetCountOnLaunch=true，与 1.2.2 一致） | RESUME.md |
| msfix-ui / layercheck / matgap / wallgap / testfix | 小线程笔记（退回层入口、材料曲线 CSV 无导入、墙隙证书门） | 各自 RESUME/notes/NOTES |
| knot3、knotneedle、pile3、pilesleep、emptynotch、cfend、rcvease | 各线程工具与补丁（knotneedle/full-wip.diff、probe.diff、stagepos.patch；pilesleep/experimental-friction-modes.diff 等） | 脚本、补丁、ident/cost 摘要 |
| knownissues | 已知问题清单草稿与探针测试源码 | inventory*.md、*.swift |
| testbase | 基线测试分类 | classification.md、run_base_tests.sh |
| milestone / freeze / tools / l10n / videos / wallpinch-gates / merge-u / v122pkg | 里程碑审计、闸门摘要、通用脚本、本地化扫描脚本、视频摘要、wallpinch 闸门 feel/progress、合并校验脚本、1.2.2 包清单 | 对应小文本 |
| req-supplement | 需求补充包解压副本 | 未复制：与未跟踪的 `docs/BalloonSpace-2D-Requirements-Supplement-2026-12-02.zip` 内容相同 |
| v122 | 1.2.2 基线源码快照（GitHub main `869ad59b11`） | 未复制：可从 GitHub 重新取得；tests 源码以仓库为准 |

无独有内容（仅 CSV/.bsol/日志/PNG/二进制/构建缓存，结论已在 HANDOFF 条目中）：births、edgesnap、equiv、jk-frozen、logs、mainprobe、mainprobe-frozen、onscreen、perf-baseline、prodrepro、prof、rcneck、sidepress、spikeaudit、spikes1206、treble-edge、vs-frozen、wgx-frozen、heartnotch、rextdefault、restorefreeze、scratch、scratch-*（各线程临时草稿，其内小脚本未复制）、build-*.log、merge-*.log、*.json 任务描述。

## 不确定、未处理

- 少数线程的 worktree 内提交标注「not pushed」（早期笔记）；takeover-guide 7.2 记录这些分支已在 22:55 推到 origin，本次未重新核对分支列表。
- scratch-* 里若有无人记录的小脚本，未逐个检查（按任务要求只读小文本且控制成本）。
