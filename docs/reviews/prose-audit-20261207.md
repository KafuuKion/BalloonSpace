# 全项目文档清洗审计（2026-12-07）

用户 2026-12-07 的指令：审计所有非结构化文档和给 agent 读的文字，清理过时或互相矛盾的文档、说法和要求，以及一次性过程残留；**用实测证明留下的文字值得占用上下文**；用户的要求与决定，除非用户明确说过已不再生效、不再需要或已被取代，一律不删。

## 1. 基准与提交

- 基准：`0b044ede`（`claude/2d-continuation`），开工时工作区干净。
- 提交（每个都可以单独 `git revert`）：

| 提交 | 内容 |
|---|---|
| 55f3acfd | HANDOFF-PROGRESS.md 的 12-02 至 12-07 逐条记录原样移到 `docs/handoff/2d-progress-log-20261202-20261207.md`（字节相同，`git log --follow` 可追）；HANDOFF 只留现状与新条目 |
| d5a37056 | README、PROJECT_MAP、PROJECT_STATUS 与现状一致：1.5.x 冻结、2D 线在续做、Package 有 3 个 test target |
| a3bfac88 | AGENTS.md 分节重排；原文按字节保存在 `docs/handoff/entry-history-20261207/AGENTS.md` |
| 70d2d9a9 | 需求与约束：被取代的条目原地加注，12-05 至 12-07 的用户裁决原话补进 confirmed-current.md 顶部 |
| 55be96e4 | 8 份历史设计文档加状态注；`docs/handoff/README.md` 说明哪些是现行、哪些读起来像指令但不要照做 |
| a922bc78 | 开发指引、PROJECT_LAYOUT、scripts/README、data/README、测试数据 README、历史查询入口与现状一致 |
| ae8dae3f | 60 fps 原则与 R21「公开 API」原地加注 |
| cfe75e85 | `scripts/dev/prose_metrics.py`（只读度量脚本） |
| 8b760edb | 第 3 节实测指出的 4 处易误读的地方 |
| （本报告） | 本页、HANDOFF 条目 |

截至 cfe75e85 合计 33 个文件，+669/−317 行；其中 248 行是日志原样搬家，159 行是度量脚本。

## 2. 度量（`python3 scripts/dev/prose_metrics.py [--rev 0b044ede]`）

字数按字符计；以中文为主的文本大约每 1 至 1.5 个字符一个 token。

| 读物 | 0b044ede | 现在 |
|---|---:|---:|
| AGENTS「先读」1 至 5 项（AGENTS、STATUS、需求、约束、LAYOUT、长期要求、开发指引） | 62,743 | 68,132 |
| 2D 线另读（HANDOFF-PROGRESS.md + takeover-guide.md） | 209,656 | 18,331 |
| **接手 2D 线的必读合计** | **272,399** | **86,463**（−68%） |
| HANDOFF-PROGRESS.md 单文件 | 193,503 | 1,591 |
| 现行文档中目标缺失的链接：ignored 本地数据 / 从未进入任何 Git 提交 / 曾提交后丢失 | 31 / 33 / 0 | 30 / 32 / 0 |

必读核心增加了 5.4k 字符，来源有三处：
- 12-05 至 12-07 的用户裁决补进需求。这些原来只在 19 万字的日志里。
- 被取代条目的原地注。
- AGENTS 新增三条事实：2D 线入口、本地证据链接、测试数据守卫按检出安装。

日志移走后，这些内容是接手时唯一能读到它们的地方（见第 3 节实测）。

缺失的链接目标没有一个是「曾提交后丢失」。都是 ignored 的本地数据，或者从未进入任何 Git 提交、只在原 Mac 或 Drive 上的资料，所以不是断链，不删。AGENTS「Storage」节和 data/README 已写明这一点。`storage_check.py` 把它们记为 `broken_current_link`（67 条；清洗前 68 条，data/README 的 exports 链接改成了纯路径）。

## 3. 实测：新接手 agent 只读入口文档能否答对

两个 Sonnet agent 各答同一套 20 个接手问题。两者都只能从 AGENTS.md 和 README.md 出发，顺着它们给出的阅读顺序和链接读；不许全库搜索，不许查 git 历史，每个答案要注明出处行。
- 一个读基准 `0b044ede`（只用 `git show 0b044ede:<路径>`）。
- 一个读清洗后的 `cfe75e85`。

问题覆盖：
- 分支与推送、签名发布、1.2.2 手感数值的角色、新选项默认值、默认值由谁定；
- 测试命令与范围、test target 数、测试数据位置、守卫是否生效；
- BalloonBox、屏上测试、Donut 专用修法、帧率目标、私有 API；
- 逐位闸门、项目是否暂停、docs/handoff 是否现行、R15、预览尖刺、里程碑后的记录位置。

| | 基准 0b044ede | 清洗后 cfe75e85 |
|---|---|---|
| 答对 | 16 | 20 |
| 答错 | 1（Q14：私有 API「禁止」。依据是开发指引与约束里已被 10-17 政策取代、当时没有注的旧句） | 0 |
| 找不到 | 1（Q9：守卫是否生效。README 只写「已安装」） | 0 |
| 不完整 | 2（Q1：能否推送未完成工作，未找到用户原话。Q16：README 写「项目暂停中」，与 PROJECT_STATUS 矛盾，只能自行取舍） | 0 |
| 中等把握 | Q1、Q16、Q17、Q18 | Q18（R15 原文在需求表第 288 行，该 agent 只读到第 200 行；已在接手指引里加了指向） |
| 读的文件 / token | 12 个 / 约 9.7 万 | 17 个 / 约 10.8 万 |

结论：
- 清洗后，新接手 agent 只读入口文档就能全部答对。基准下有 1 个错答、1 个找不到、2 个不完整，原因都是入口文档里过时或缺失的说法。这些说法现在都已改正或原地加注。
- 两个 agent 的实际 token 消耗相近。基准 agent 只读了旧 HANDOFF 的前 80 行，正好是最旧、含过时指令（如 subagent 上限 2）的那一段。19 万字符的日志并没有被整篇读入，它的代价是误导，而不是 token。清洗的收益主要体现为答对，第 2 节的「必读合计」是上限而不是实测消耗。
- 每份必读文件都至少给出了一题的出处。接手指引覆盖 16 题，confirmed-current 覆盖 10 题，约束覆盖 6 题。PROJECT_LAYOUT 与 README 没有直接答题，它们承担导航作用，内容短（2.6k 与 2.3k 字符）。长期要求 README（1.5k）只提示原件已改写。
- 清洗后那次测试指出的 4 处易误读的地方，已在 8b760edb 修正：
  - 约束里的 60 次/秒；
  - 「不启动 App」；
  - 闸门 README 里的「里程碑跑全量」；
  - 第 3 节 tmp 路径与 7.3「已删除」。

## 4. AGENTS.md 改写的逐句核对

`python3 scripts/dev/prose_metrics.py --coverage docs/handoff/entry-history-20261207/AGENTS.md AGENTS.md`：原文 96 句，76 句原样保留，20 句改写或合并。逐句去向：

| 原句（节选） | 现在的位置 |
|---|---|
| Start with PROJECT_STATUS, current requirements, constraints, PROJECT_LAYOUT | Read first 第 1 至 3 项 |
| The status distinguishes local integrated code, cloud experiments… | Read first 第 1 项第二句 |
| Historical handoffs remain provenance | Read first 节末段，并写明范围（takeover guide 与 threads 除外） |
| Read persistent user principles… | Read first 第 4 项 |
| Use docs/development-guide.md for engineering conventions | Read first 第 5 项 |
| Respect current user instructions over historical task envelopes | 第 3 行：Current user instructions override this file, historical task envelopes and older docs |
| Directory responsibilities and lifecycle are defined in PROJECT_LAYOUT.md | Read first 第 3 项 |
| follow data/README.md for retained project data | Storage 节第 1 条 |
| concise source/scripts/docs belong in Git；retain concise useful source, summaries and restoration entry points in Git | Session close 第 3 条（两句合并） |
| large binaries, cold carriers and forensic inventories stay ignored…；Large generated outputs… stay ignored and indexed | Session close 第 3 条（两句合并） |
| A same-volume move is 0 B physical reclamation | Session close 第 7 条 |
| The user's 2026-10-14 … approval authorizes … | Git history 节第 1 条，原句不变；链接改为路径并注明只在本地、不在 Git |
| Cold preservation uses `xz -9`, inventory/hash verification and a full restoration test… | Session close 第 4 条（与另一处 xz 规则合并） |
| Keep historical references intact in frozen evidence and resolve them through the migration ledger；update live invocation paths | Session close 第 5 条 |
| Use scripts/dev/test_output_paths.py；the repository pre-commit guard rejects…；See test-data policy | Test data 节第 3 段；补了「按检出安装，安装前不生效」 |

用户要求与决定一条未删。Models 节（Luna/Terra/Sol）原样保留，是否仍有效见第 7 节。

## 5. 各区域的结论

**入口文件**（AGENTS、README、PROJECT_STATUS、PROJECT_LAYOUT、PROJECT_MAP、开发指引、scripts/README、data/README）：与当前树核对后改正了这些说法：

| 原说法 | 实际 |
|---|---|
| 「Package 未配置 test target」 | 有 3 个 |
| run_release_tests 只跑 Core 与 MeshKit | 3 个 test target 都跑 |
| 「项目暂停期仅保主树」 | 暂停已结束 |
| 「保持 1.5.17 基准，本轮不恢复 test targets」 | 本分支在续做 2D，test target 已恢复 |
| `data/exports` 链接 | 从未进入 Git |
| 测试数据守卫「已安装」 | 本检出未安装 |
| history_identity `--path` 示例 | 依赖本检出没有的 ignored 原始文件，已写明退路 |

本仓库没有 CLAUDE.md、.cursorrules、.kiro/、skills 或 CI 配置。

**需求与约束**（docs/requirements）：共 21 处原地加注，原文不动：confirmed-current.md 10 处，constraints.md 8 处，project-completion-status、project-principles、开发指引各 1 处。加注的都是用户后来明确取代的内容：
- 暂停已结束；
- 并行调度规则已更新；
- 屏上测试已允许；
- `claude/2d-continuation` 已允许推送；
- 私有 API 按 10-17 政策；
- 50 fps 临时目标；
- Donut 接缝的定案；
- R02/R22 等。

12-05 至 12-07 的 7 条裁决原话补在 confirmed-current.md 顶部。不确定是否仍有效的条目没有加注，列在第 7 节。

**历史设计文档**（docs/*.md 中写于 09 至 11 月的 8 份）：标题下加一行状态注，说明写成时间、哪些已过时、现行内容在哪。正文不动。

**docs/handoff/**：除接手指引、threads/、12-02 至 07 日志和 entry-history 外，其余 111 个文件约 1.7 MB，全是 09 至 11 月的交接与设计记录。每个都被 `data/indexes/*`、源码注释（如 `Sources/BalloonWorld2/*.swift`、`UnifiedRows.swift`）或冻结档案引用，移动会让这些引用失效，所以**一个都没有移到 `__deprecated`**。新增的 `docs/handoff/README.md` 列出这些内容：
- 12 份读起来像现行指令的文件，以及不要照做的原因；
- 被引用但从未进入 Git 的 6 个目标；
- 冻结文件内部的 2 处悬空引用。

**一次性过程残留**：唯一像残留的是 `docs/BalloonSpace-2D-Handoff-2026-12-02/PROGRESS-TEMPLATE.md`，但同目录 START.md 第 9 行引用它，保留。

## 6. storage_check（2026-12-07）

`python3 scripts/dev/storage_check.py`：`ok=false`，可用 55.6 GiB（下限 10 GiB），SwiftPM 缓存 0 B，GitAI 日志 0 B，登记的工作树 1 个（`data/worktrees/wetrigid`，进行中的线程）。两项 error 都是清洗前就有的：
- `invalid_data_lifecycle_index`：`data/build-evidence` 目录不存在。
- `broken_current_link` 67 条：都是本地或 Drive 证据，见第 2 节。

## 7. 待用户决定（没有替用户改）

1. **测试数据 pre-commit 守卫**：`python3 scripts/dev/install_test_data_hook.py` 会在本检出的 `.git/hooks/` 装一个钩子。权限分类器拒绝了我自动安装，要不要装？
2. **模型与调度的旧规则**：AGENTS「Models」节（Luna/Terra 日常、6.1 Sol 难题）和 constraints.md 第 51 至 53、57 行（云端 5 至 6 个 subagent、Luna XHigh/Max 等 Codex 时期的约定）是否仍有效？现行调度以 12-07 00:05 的指令为准，已写在 confirmed-current.md 顶部。
3. **Windows 移植**（constraints.md 第 55 行「长期收尾阶段」）：与此前的冻结说法是否一致，仍按此执行吗？
4. **已过期的过程记录能否移到历史副本**：
   - confirmed-current.md 约第 159 至 219 行，是 10-23 至 10-25 旧路线的证据与过程记录；
   - constraints.md 第 60、62 行（10-14 的空间波动、10-02 的提醒），以及第 76 至 86 行（Codex 工作树根、云端 r85 同步）。

   这些不是要求本身，但每个接手 agent 都要读。移走可再省约 1 万字符，移动前会原样存一份副本。
5. 按压 Q44（2 cm / 20 N）与 Q20/Q21 的时长：仍是待定吗？
6. Bunny 耳根、Donut 条纹两项：在统一算法下还要单独验收吗？

## 8. 复现

```bash
python3 scripts/dev/prose_metrics.py --rev 0b044ede
python3 scripts/dev/prose_metrics.py
python3 scripts/dev/prose_metrics.py --coverage docs/handoff/entry-history-20261207/AGENTS.md AGENTS.md
python3 scripts/dev/storage_check.py
```
