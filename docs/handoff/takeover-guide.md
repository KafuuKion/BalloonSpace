# BalloonSpace 2D 接手指引（给后续接手的 agent，2026-12-06 晚）

本页写给之后接手的 agent，包括能力较弱的 agent。按本页的顺序与判据做，就不会把项目带偏。每一步都给出确切命令、通过/不通过的判据、不通过时怎么办。拿不准时，**停下来把情况写进 HANDOFF 并问用户**，不要猜。

配套文件：

- 待办清单（做什么）：[docs/reviews/backlog-20261206.md](../reviews/backlog-20261206.md)
- 待用户决定的默认值（不要替用户决定）：[docs/reviews/pending-decisions-20261206.md](../reviews/pending-decisions-20261206.md)
- 各工作线程的接手说明：`docs/handoff/threads/<slug>.md`（已从各分支摘到本分支；若某个还没摘来，用 `git show <分支>:docs/handoff/threads/<slug>.md` 读），见第 7 节
- 闸门脚本说明：[scripts/dev/gates/README.md](../../scripts/dev/gates/README.md)
- 进度入口：[HANDOFF-PROGRESS.md](../../HANDOFF-PROGRESS.md)（现状摘要＋2026-12-07 起的新条目）。2026-12-02 至 12-07 的旧条目在 [2d-progress-log-20261202-20261207.md](2d-progress-log-20261202-20261207.md)，很长，只按时间搜，不要整篇读。本页说的「HANDOFF xx:xx 条」都在那个文件里。
- `docs/handoff/` 其余文件都是历史记录，哪些读起来像现行指令但不要照做，见 [docs/handoff/README.md](README.md)。

## 1. 开工前必读（按顺序，约 15 分钟）

1. `AGENTS.md`：存储、数据、测试数据、会话收尾规则。
2. `docs/requirements/confirmed-current.md` 的前 80 行：用户 2026-12-03 至 12-07 的裁决原话，最上面是 12-05 至 12-07 的补记。
3. 上面的待办清单与待决定页。
4. `git log --oneline -15`，以及 HANDOFF-PROGRESS.md 的现状段与最后几条。要查 12-07 之前的条目，用 `grep -n '^- 2026-12-06 HH:MM' docs/handoff/2d-progress-log-20261202-20261207.md`。
5. `git worktree list` 与 `ps -axo pid,etime,command | grep -E 'sidepress-probe|swift-build|swift-test'`：确认有没有别人正在跑的构建或线程。**不要重复启动别人正在做的事。**

## 2. 硬规则（违反任何一条都要先停下）

- **项目身份**：本机同时有另一个项目 BalloonBox。它的文件、进程、构建一律不碰。结束进程只按确切 PID，且只结束自己启动的。
- **分支与同步**：按用户本轮明确授权的目标分支执行提交与推送；推送前回读远端目标分支并确认快进关系，禁止强推。该授权只适用于本轮明确范围，不构成未来自动推送 `main` 的常设授权。`codex/paused-1.5.17`仍不在本轮范围内。对外发布、签名及公证仍需单独授权，并遵守个人资料边界。
- **冻结文件**：`docs/releases/2d-milestone-20261206.md` 已冻结，只收勘误。里程碑后的进展只写 HANDOFF-PROGRESS.md。
- **不碰的文件**：未跟踪的 `docs/BalloonSpace-2D-Requirements-Supplement-2026-12-02.zip` 原样留着。`~/Library/Application Support/BalloonSpace/` 下 9 月 28 日的 settings.json 与 world.json 不碰。
- **物理原则**（用户定）：
  - 七个形状族用同一套通用算法，不写族专用代码，不加人为的力。
  - 1.2.2 的手感：用户原话是「迭代之后，手感可以用 1.2.2 作对照检查（sanity check）」（confirmed-current.md 2026-12-03 第 3 条），物理不整体向 1.2.2 收敛。开发方的做法更严：把当前数字当作默认路径的不变量，即回弹 37.1/18.5/15.6/13.0 mm、拖拽滞后均值 19.2 mm（最大 28.7）、落地压缩 27.9 mm。改变这些数字的改动只能做成选项，写明代价，由用户决定。
  - R15：退避不许突然把球抛出去（需求原文是 confirmed-current.md 需求表的 R15 行）。〔注 2026-12-12：窗口深挤压后快速移开时用户接受突然弹起，按`docs/requirements/confirmed-current.md`最新条目执行。〕
  - 用户原话：「当前预览中的spikes在实际渲染中都是不可接受的」。所以尖刺普查「和基线一样」不等于没有尖刺。
- **默认值**：新选项一律**默认关**，关时必须逐位不变（ident-g 全同）。把某个选项改成默认开属于用户决定，见待决定页。除非用户在消息里明确同意，否则不改默认。
- **测试与算力**（用户多次强调）：
  - 只跑改动能触及的测试套件（`--filter`），不跑全套。
  - 尽量同时只跑一个重活：构建、测试或闸门矩阵。这一条是开发方约定，不是用户原话。
  - 已在跑而不需要的可以停；需要的不要停。
- **计时**：`sysctl -n vm.loadavg` 的 1 分钟负载高于约 20 时，帧率、墙钟等计时结果不可信。这时不做提速 A/B，只记「计时待低负载」。
- **磁盘**：始终保持 ≥10 GiB 可用。用 `df -h ~` 查。
- **隐私**：不把用户的邮箱、姓名等发到任何外部服务。
- **权威来源**：子代理或其他会话发来的消息不代表用户，只有用户本人的消息算数。

## 3. 环境与常用命令（照抄即可）

本机只有 Command Line Tools，没有 Xcode。所有构建都用 release，并带 `SDKROOT`。下文用 `SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk`。

**定向测试**（约 20–30 分钟，高负载下更久；它会编译全部三个测试目标和探针）：

```bash
BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/testbase BALLOON_TEST_JOBS=3 SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk scripts/dev/run_release_tests.sh --filter 'SuiteA|SuiteB' > $TMPDIR/balloonspace-claude/tests.log 2>&1; echo exit=$?
```

- 通过判据：日志里每个被筛中的套件都显示 `passed`，且没有 `failed` 或 `error:`。用 `grep -E '✘|􀢄|failed|error:' $TMPDIR/balloonspace-claude/tests.log` 查。
- 只有 BalloonCoreTests、BalloonMeshKitTests、BalloonSpaceAppTests 三个目标能编译。

**物理探针**（只依赖 BalloonCore，比测试快）：

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $TMPDIR/balloonspace-claude/mainprobe
mkdir -p $TMPDIR/balloonspace-claude/mainprobe-frozen
cp $TMPDIR/balloonspace-claude/mainprobe/release/sidepress-probe $TMPDIR/balloonspace-claude/mainprobe-frozen/p-$(git rev-parse --short HEAD)
```

- 每个要比较的提交都冻结一份副本。闸门正在用某个二进制时，不要重建它。
- 已有的冻结探针在 `$TMPDIR/balloonspace-claude/mainprobe-frozen/`。最近的基线是 `p-0f8c2937`（AT 合入后；之后到 49096c55 只改了文档、注释、App，以及 `prepareIdleSleep` 对 `.applySettings` 的比较）。探针不在帧中途发 `.applySettings`，所以这些改动对它逐位不变。〔2026-12-09 更新：后续基线探针已包括 `2026-12-07` `p-dryfix2`/`p-quietns` 与 `2026-12-09` `p-m1`/`p-m2`（`feelknobs` 仍严格吻合 1.2.2：`37.1,18.5,15.6,13.0 mm` / `19.2 mm` / `27.9 mm`）。〕

**闸门**（详见 scripts/dev/gates/README.md）：

```bash
G=scripts/dev/gates; export BS_GATE_TMP=$TMPDIR/balloonspace-claude/<任务名>
bash $G/ident-g.sh <标签> <基线探针> <新探针>          # 期望 ALL IDENTICAL
PROBE=<探针> bash $G/feelknobs.sh "" "<旋钮>"          # 期望 37.1,18.5,15.6,13.0 / 19.2 / 27.9
bash $G/vscore.sh <探针> $BS_GATE_TMP/vs-off ""        # 尖刺普查（约 20 分钟）
bash $G/vscore.sh <探针> $BS_GATE_TMP/vs-on "<旋钮>"
python3 $G/vcmp.py off:$BS_GATE_TMP/vs-off/vsp on:$BS_GATE_TMP/vs-on/vsp
bash $G/matrix.sh rpop <探针> $BS_GATE_TMP/rp-on "<旋钮>"   # 退避返回矩阵（约 15–25 分钟）
python3 $G/rpop-summ.py $BS_GATE_TMP/rp-on
bash $G/matrix.sh wsweep <探针> $BS_GATE_TMP/ws-on "<旋钮>" # 快速扫窗矩阵
python3 $G/wsweep-summ.py $BS_GATE_TMP/ws-on
```

**App（上屏）**：只由主线程做，一次一个实例。

```bash
BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/build-app BALLOON_SVG_AUTHORING_RUNTIME=none SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk bash scripts/build_app.sh release dev
```

- 〔2026-12-09 更新：Milestone 3 含 R24 打包/便携 Python+NumPy 时，使用 staged `BALLOON_SVG_AUTHORING_RUNTIME=<staged_dir>` 而非 `=none`。〕

1. 构建产物是 `build/BalloonSpaceNC7DailyDev.app`。
2. 启动前确认 `~/Library/Application Support/BalloonSpace/SVGNextCandidate-SolutionA` 不存在。
3. 后台启动 `build/BalloonSpaceNC7DailyDev.app/Contents/MacOS/BalloonSpaceSVGFuture`，输出重定向到 tmp 日志。
4. 用 `build/BalloonSpaceNC7DailyDev.app/Contents/MacOS/balloonctl` 控制：`ping`、`list`、`add`、`inflate`、`menu --action X`、`hotkey --action X`、`capture`、`quit`。
   - 不要用 `balloonctl retreat`，它会写 `~/Library/Logs`。
   - 用户对截屏权限答过「Not now」，只能用 `balloonctl capture`。
5. 退出后执行 `mv -n` 把 `SVGNextCandidate-SolutionA` 移到 `$TMPDIR/balloonspace-claude/onscreen/dataroot-N`（N 取下一个未用的号；1–5 已用）。再确认上层目录仍只有 9 月 28 日那两个文件。

**提交与推送**：按本轮授权目标分支，先回读远端确认基线与快进关系，再正常推送；不得强推。核验远端目标分支已包含提交。

```bash
git commit -q -F - <<'EOF'
<一句话标题>

<为什么改、改了什么、跑了哪些测试和闸门及结果>

Co-Authored-By: <你的模型署名>
EOF
target_branch=main  # 2026-12-15本次授权的目标，后续按实际授权设置
git fetch origin "$target_branch" &&
  git merge-base --is-ancestor FETCH_HEAD HEAD &&
  git push origin "HEAD:refs/heads/$target_branch"
git ls-remote origin "refs/heads/$target_branch"   # 回读并核对远端提交
```

HANDOFF 条目的时间用 `date '+%H:%M'` 取，本机时区 +08。

## 4. 流程 A：合入一个线程分支上的「默认关」选项

适用于第 7 节表里的分支。每一步不通过就停在那一步，不要往下走。

1. **读说明**：`git show <分支>:docs/handoff/threads/<slug>.md`，再读 `git log --oneline claude/2d-continuation..<分支>`。
2. **审阅差异**：`git diff claude/2d-continuation...<分支> --stat`。
   - 判据：只动了 Sources/BalloonCore、对应测试、`scripts/dev/sidepress-probe`、文档。
   - 动了 App 设置、默认值或别的分支的文件，先问用户。
   - 不认识的改动不合。
3. **逐个摘取**：`git cherry-pick <提交>`，按顺序摘。
   - 有冲突时，只在确定两边意图时手工合并。
   - 拿不准就 `git cherry-pick --abort`，在 HANDOFF 记下冲突文件，留给下一个更强的 agent 或用户。
4. **逐位不变**：按第 3 节构建并冻结新探针，然后 `ident-g.sh <标签> <最近基线> <新探针>`。
   - 判据：输出 `ALL IDENTICAL`。
   - 不全同：说明选项「关」时也改了物理。`git reset --hard <摘取前的提交>` 撤掉（只在本地、尚未推送时），在 HANDOFF 记录哪一项不同，不推送。
5. **定向测试**：`--filter` 写线程说明里给的测试名，加上改动文件明显相关的套件。
   - 判据：全部通过。
   - 新测试不通过：先看是不是测试本身的假设错了（说明里通常写了「未运行、不确定」的地方）。只改测试里明显的笔误或假设，不改物理。改不动就撤掉这个提交，并记录。
6. **记录与推送**：在 HANDOFF 写一条，内容包括时间、合了哪些提交、ident-g 与测试结果、选项默认关、改默认待用户定。然后推送并核对远端。

**省算力的批量做法**：几个分支都是默认关时，可以全部摘取后只构建一次探针、跑一次 ident-g、跑一次合并 filter 的测试。某一步不通过时，逐个 `git revert` 找出是哪个提交，二分即可。能力较弱时，宁可一个一个合。

## 5. 流程 B：评估把一个选项改为默认开（只评估，不改默认）

1. 用同一个冻结探针，分别跑选项开与关：feelknobs、vscore+vcmp、`matrix.sh rpop`、`matrix.sh wsweep`。涉及侧压时，再跑线程说明里的侧压接缝测量。
2. 判据（全部满足才算「可以推荐」）：
   - 手感：开时的四个回弹值、拖拽滞后、落地压缩与关时完全相同。
   - 尖刺：开时可见尖刺帧数不多于关时，峰值不高于关时。若只在某类场景变多，要像 22:20 那条一样按场景/阶段/离结距离拆开，说明原因。
   - rpop：两边都 `pops 0, failed 0, drops 0, throws 0`。开时 jerk ≥ 60 与面积 < 0.7 的例数不多于关时。
   - wsweep：拒帧数不多于关时。
3. 把数字写进待决定页对应的一项，并写开发方建议，由用户决定。**不要自己改默认。**

## 6. 流程 C：修一个缺陷

1. 先写一个能复现的测试（Swift Testing，放 `Tests/BalloonCoreTests` 或 `Tests/BalloonSpaceAppTests`，仿照同目录现有测试），确认它在修之前失败。
2. 用最小的改动修好。物理改动必须对所有族一样，不碰手感。
3. 定向测试通过。物理改动还要跑 ident-g：若修复本应改变某些结果，就跑流程 B 的闸门说明差异。
4. 提交、HANDOFF、推送。

## 7. 截至 2026-12-06 23:00 的分支与工作树（接手时先核对 `git worktree list` 与 `git log --oneline -15`）

### 7.1 已合入 `claude/2d-continuation`（22:40 主线程摘取，11 个提交）

- 合入后的探针 `p-f148c055` 对合入前的 `p-0f8c2937`：ident-g **ALL IDENTICAL**（`$TMPDIR/balloonspace-claude/ident-merge-f148.txt`）。即所有新选项关时，默认物理逐位不变。
- 定向测试（22:51，`RigidFrameEnd|RetreatLayerEntryBound|L3RigidPushCap|ReturnExtrusionEntry|RetreatReturn|CollapsedFrameEnd|ClosingWallPinch|IdenticalSettings`，8 个套件 19 项）：18 项通过。BI 的 `squeezedRoundMovedBehindReinflatesWithinTheFrameBound` 中模式 2 一条实测 47.4 mm，超过 41 mm（模式 1 与关时对照都对）；该条已改为 `withKnownIssue`，原因与修法见 `docs/handoff/threads/layerentry.md` 第 2 步。BA、BJ 的新测试都通过。
- 冲突（`PhysicsWorld.swift`、探针 `main.swift`、`SoftBalloon.swift`）都按「两边都留」解决，没有改任何一边的逻辑。

| 原分支 | 原提交 → 主线提交 | 内容 | 合入后剩下的事 |
|---|---|---|---|
| `claude/2d-rigidend` | 02acff34 → e1293acc | 刚性模式（柔软度 0）帧末检查改跑下一帧的严格试算；气体更新拒帧记到正确的球。默认路径的正确性修复，只影响柔软度 0 | 湿＋刚性缺陷已修（见下面 wetrigid 一行） |
| `claude/2d-l3cap` | 3523f1a1 → 28e4a347；说明 833da213 → d5c47fae | 缺口 A：L3 刚性推出每子步封顶 `l3RigidPushCap`（关，旋钮 `l3cap=1`）。缺口 B：退避返回挤出的入口在下一帧更长时不再过期（默认路径修复，恒定帧长下逐位不变） | `docs/handoff/threads/l3cap.md`：闸门、默认值待定 |
| `claude/2d-layerentry` | 62a81681 → 80468a1b | 进入前/后层 0.35 s 内的位置上限 `retreatLayerEntryBound` 0/1/2（关，旋钮 `layerentry`） | 第 2 至 6 步在旁支 `claude/2d-layerentry2` 做完，12-07 已摘取合入（db24b83f 至 9d0d5420，只有测试诊断、说明与数据）。两种模式都不宜改默认；模式 2 的两个候选修法待定，wsweep 未跑（layerentry.md） |
| `claude/2d-halfwin` | 6a9e55d8 → 1e9b1f42 | 半高窗口与一帧跳入窗口的提早退避 `closingWallPinchEscape`（关，旋钮 `wpescape=1`，只在 `wallpinch=2` 时起作用） | 闸门已跑完。收益大，但可见尖刺帧变多，等用户上屏定（halfwin.md「闸门结果」）。剩下：取回测试（分支提交 cf9bcd42，未编译）、查 rpop 新增尖刺的来源 |
| `claude/2d-neckspike` | 00fac376、7016a2b1、18b97575、31eed846、fa9e09b2 → 4cbc13ac、d7e29528、70d9d415、0fae8ac9、26f66402 | 膜最小弯曲半径 `membraneBendLimit`（关），候选 `bendlim=120,bendlimover=0,bendlimscope=2` | 两处审查缺陷已在主线 5ea364dd 修好（ident-g 全同，34 项测试通过）；第 5 步（候选开的闸门）12-07 已完成：外凸尖刺帧 1849 → 482，手感不变，但 Heart 接缝 1.70 → 1.82 mm，结果在待决定页第 7 项。剩第 6 步（未确认的问题）与用户上屏后的决定。**`c13e883f`（范围 4/5）只在分支上，改手感，不要合** |
| `claude/2d-pilenap` | 739aa43d → f148c055 | 入睡抖动带 `sleepJitterBand`（关，旋钮 `sleepband`，候选 `bfavg=9,deepover=2,sleepband=0.5`） | `docs/handoff/threads/pilenap.md` 第 4 步起。分支上 d8d43f0e 是未构建的 `cornerwin` 草稿，**不要合** |
| 主线 12-07（无旁支，见 HANDOFF 12-07 当日条目） | — | 关闭「静止气球休眠」时也跑静止计数 `quietCountWithoutSleep`（关，旋钮 `quietnosleep=1`），让模式 3 在休眠关时也按住松弛的球 | 待决定页第 13 项，建议开；测试 `SlackCreepSleepOffTests` |
| `claude/2d-wetrigid`（12-07 09:10 摘取） | 59bc243c、89f0fd5c、43ce6eec、6bb9d20f → 69e40b6e、44ed6a66、2cf20704、e3639d5f；主线后续 6dcfc9cd | 柔软度 0 的三个每帧拒帧缺陷都已修：含水的腔不冻结（湿）；冻结面积超出姿态的边长上限域、或姿态没有域时，改在该姿态的 bulk demand 上取冻结面积（干 Treble）；无气的腔在刚性开始时不冻结（放空后的球，七族）。默认路径修复，只影响柔软度 0；ident-g 对 p-e3639d5f 全同，`WetRigidTests|RigidFrameEndTests` 全过、无已知问题 | 无。说明与死路（把面积夹进域内会让刚性 Treble 逐帧缩到放空面积）见 `docs/handoff/threads/wetrigid.md` |

### 7.2 未合入（分支都已推到 origin，22:55）

| 分支 | 内容 | 接手说明 |
|---|---|---|
| `claude/2d-pressknot` | 按住按压时结口折叠的机理；诊断选项 `commandHoldReactsOnChamber`（9e8d2577，关，**不是修复**，ident-g 全同、未跑 Swift 测试） | `docs/handoff/threads/pressknot.md`；不合，除非做出了真正的修复 |
| `claude/2d-firstpuff` | 首吹限速默认开 d4525d09 | 待决定页第 5 项；用户同意后只 `git cherry-pick d4525d09`，并把 GasNetworkTests `testRampToStandardCompletesOverTransition` 的等待延到约 1 s〔2026-12-09 更新：`claude/2d-firstpuff`（`d4525d09`）的核心改进已并入 Milestone 1（`b316d2c5`）。〕 |
| `claude/2d-halfwin` 的 cf9bcd42 | AW 未编译的两个半高窗口测试 | halfwin.md 第 3 步（改为 `git cherry-pick cf9bcd42`） |
| `claude/2d-neckspike` 的 c13e883f | 范围 4/5，改手感 | 只作记录 |
| `claude/2d-pilenap` 的 d8d43f0e | `cornerwin` 草稿，构建被杀，无任何测量 | 只作记录；要用先编译、ident-g、闸门 |
| 更早的 `claude/2d-mass`、`knotneedle2`、`waterpuff`、`windowsweep`、`seam-candidates`、`worktree-agent-a1cfbcd1b80312240` | 已否决或原型（HANDOFF 里各有一条说明） | 不合；用 `grep -n '<分支名>' HANDOFF-PROGRESS.md` 查结论 |

### 7.3 工作树与临时数据

- 工作树：`data/worktrees/` 下的 7 个工作树已在 22:55–23:00 用 `git worktree remove` 全部移除。移除前它们都没有未提交改动，halfwin、pilenap 的改动先提交到各自分支。分支都已推到 origin；需要时 `git worktree add data/worktrees/<名> claude/2d-<名>` 可原样重建。
- 临时数据：`$TMPDIR/balloonspace-claude` 与 `$TMPDIR/balloonspace-gates` 已在 2026-12-07 抢救并删除。小文本（RESUME/NOTES、工具脚本、补丁、摘要）在 `data/investigations/tmp-salvage-20261207/files/`；旧条目与线程说明里提到的 `$TMPDIR/balloonspace-claude/...` 下的已有文件，按该目录 README 的映射表到这里找。第 3 节命令里的 `$TMPDIR/balloonspace-claude/...` 只是构建与输出目录，运行时会重新建立。冻结探针和闸门输出的大文件没有保留，需要时从提交重新构建（见第 3 节）；`balloonspace-gates` 的源码本来就在 `scripts/dev/gates/`。

**〔12-07 已修并合入主线（湿 69e40b6e；两个干刚性缺陷 6dcfc9cd），见 7.1 wetrigid 一行；以下为原文，只作记录〕** **已知但未修的产品缺陷（线程 BA 读码，未运行确认）**：柔软度设为 0 时，含水的球从刚性模式开始的第一帧起就被拒帧，App 约 3 s 后失败。原因是 `updateWorldFreeze` 给所有非喉道区域设了 `frozenArea`，而湿腔目标 `resolveSharedWetTarget`（RegionSelectedDryReference.swift 约 377 行）遇到 `frozenArea` 非空就抛 `invalidStock`。

确认步骤：在 Tests/BalloonCoreTests 新建一个测试。用 `WaterPuffReproTests.grabRouteWorld("round")` 与 `WaterPuffReproTests.waterPuff(...)` 注一次水，再 `p.step([.applySettings(s)])`，其中 `s` 是把 `softness` 设为 0 的当前设置。之后步进 60 帧，看是否抛错。

确认后，修法要为湿腔写一个固定面积的目标：湿压、液体与排开体积都要考虑，不简单。先在待办里登记并告知用户，可以考虑临时在 App 里不允许含水时把柔软度设为 0（这是产品取舍，先问用户）。

## 8. 何时必须停下来问用户

- 任何默认值改动：待决定页列的都是。
- 合入 `main`、签名、公证、发布：仅当缺少本次目标授权时再询问；已明确授权的范围内照授权执行。
- 删除不可恢复的数据或 Git 历史（AGENTS.md 第 6 条）。
- 需要 Drive/f130 等外部数据。
- 需要屏幕录制权限的上屏核对。
- 需求之间冲突，例如按压力度 30 N 与 Q44「1 倍力度约 2 cm」：把冲突写清楚交给用户，不要自己挑一边。

## 9. 常见陷阱（都真实发生过）

- **在已应用的状态上比较「前后」**：例如 9ce7ce02 在命令已经应用后再比较设置，结果永远相等。比较「之前」时，要在改动发生前先存一份。
- **测试没覆盖到目标状态**：写「入睡后」的测试，先确认球真的入睡了（`snap.balloons.allSatisfy(\.isAsleep)`），否则测试空过。
- **算力**：`swift test` 每次都会编译全部测试目标和探针，高负载下 20–30 分钟。别为一行注释或纯文档改动跑测试。
- **工作树分支重名**：`git worktree add -b` 前先 `git branch --list 'claude/2d-*'`，名字被占就换。
- **共享构建目录**：两个构建或「构建＋闸门」不能共用同一个 scratch 路径或同一个探针二进制。冻结副本再用。
- **探针输出不是渲染**：探针是无头轮廓。可见尖刺按线程 D 的绘制量度（1 px ≈ 1.1 mm），最终仍需上屏或用户判断。
- **「拒帧」日志**：App 连续约 3 s 丢帧就失败。任何会让「每帧都被拒」的状态都是严重缺陷，回滚也救不回来，因为回滚会回到那个坏姿态。
- **子代理汇报不是证据**：合入前自己核对提交、差异与测试输出。
- **旧进度日志太长**：12-07 之前的条目在 `docs/handoff/2d-progress-log-20261202-20261207.md`。用 `grep -n '^- 2026-12-06 HH:MM'` 定位条目，用 `sed -n '<行号>p'` 读单条，不要整篇读入。HANDOFF-PROGRESS.md 本身只留现状和新条目，别让它再长回去。

## 10. 防止越陷越深（每个物理问题都适用）

- **先复现、再动手**：每个问题先有一个能复现的测试或探针场景，以及一个能量化的判据（某个闸门的数字）。没有数字，就不知道改好了还是改坏了。
- **一次只改一处**：每个尝试都做成**默认关的选项**，带探针旋钮。开、关各跑同一组闸门，不要直接改默认路径。
- **时间盒**：同一个问题最多试 **3 个方案**，或者 **2 小时**，先到者为准。仍没有方案同时过全部闸门，就停下：把每个方案的数字写进 HANDOFF，提交默认关的最好那个（或不提交），换下一项，或者交给用户。
- **变差就撤，不要补偿**：一个改动让某个闸门变差时，撤掉它。不要再加第二个改动去抵消。「补丁上加补丁」正是以前反复失败的模式：一条规则修针、又生钩，再加规则修钩、又改了手感。
- **不加特例**：不按族、场景、顶点编号、窗口速度写特殊分支。需要「只在某处生效」时，用物理上可解释的通用条件，例如「被窗口压住的顶点」「刚进入前/后层的 0.35 s」。
- **手感是红线**：任何改动只要让 feelknobs 的数字变了（哪怕 0.1 mm），默认路径就不能用它。只能做成选项，并写明代价。
- **先查死路**：动手前先读第 11 节对应项的「已试过不行」。不要重做同样的方案。

## 11. 具体实施建议（按待办项）

每项给出推荐做法、判据和已知死路。待办的完整清单与出处见 backlog-20261206.md。

### 11.1 合入第 7 节的分支（2026-12-06 22:40 已完成，见 7.1）

- 以后有新分支要合时照此做。**做法**：按流程 A 一个一个合，先合改动最小的。pressknot 不合。
- 每合一个：构建探针，ident-g 对上一个冻结探针，跑该分支的测试。
- **判据**：ident-g 全同、测试全过。
- **常见问题**：未编译过的提交可能有编译错误。只修明显的笔误，例如拼错的属性名、缺的 `try`、访问级别（测试里用 `@testable import BalloonCore`）。要改逻辑才能编译时，不要猜，撤掉这个提交，在 HANDOFF 写明错误信息。

### 11.2 柔软度 0 ＋ 含水的球每帧被拒（第 7 节末尾，疑似严重缺陷）

**〔12-07 已完成〕** 按下面的推荐修法修好并合入（69e40b6e），途中发现的两个干刚性缺陷也已修好（6dcfc9cd）。见 7.1 与 `docs/handoff/threads/wetrigid.md`。以下为原步骤，只作记录。

1. **复现**：按第 7 节写测试。若确实抛错，记下 `p.world.lastRefusal`（相位与原因）。若不抛错，记录「未复现」，到此为止。
2. **推荐修法**：在 `SoftBalloon.updateWorldFreeze`（约 16061 行起）里，**含水的区域不冻结**，`frozenArea` 保持 nil。湿腔已经有自己的体积与压力模型，刚性模式对它只需要求「不额外变形」，不必固定面积。
   - 判断区域是否湿：看 `resolveSelectedDryTarget` 走 `resolveSharedWetTarget` 的条件，即湿腔且气体量或水量不为 0。用同一个条件，不要另写一套。
3. **验证**：
   - 复现测试通过。
   - ident-g 全同（探针的场景没有柔软度 0 ＋ 水，应该全同）。
   - 再写一个测试：同样的流程，只是不注水，确认干球的刚性行为不变。
4. **若不可行**（例如湿腔在刚性模式下另有失败）：不要深挖。改做产品侧的拦截：柔软度设为 0 时若有含水的球，就拒绝这次设置并给出提示。这是产品取舍，先在待决定页写明，问用户。

### 11.3 R15 退避抛球（layerentry、l3cap、halfwin 三个分支合入之后）

〔注 2026-12-12：深挤压后快速移窗的回弹以`docs/requirements/confirmed-current.md`最新用户观感为准，以下历史判据不能单凭弹起幅度否决自然恢复。〕

- **做法**：对 layerentry 的旋钮（见该分支说明）走流程 B 的全套闸门，与 `wallpinch=2,rcvend=1` 组合着比。
- **判据**：rpop 的 jerk ≥ 60 例数与面积 < 0.7 例数下降；手感不变；尖刺不变多；无新的拒帧或丢帧。
- **若 rpop 变差**：先试分支说明里的「按刚体速度外推再封顶」变体，它保留抛入时已有的动量，只封顶新产生的位移。两个变体都不过，就停下记录。
- **已试过不行**：
  - 只夹速度（`limitRetreatSpeed`）：位置 pass 同帧仍会大幅移动。
  - 「回拉进窗」式的位置夹：决策 181 的夹子因此被移除，正常层入口不能用。
  - 在 before-wall 处设上限（`recoveryRetreatEasesOut`）：被 after-passes 版全面取代，不要再用。

### 11.4 结口与颈部的可见尖刺（neckspike 合入之后）

**〔12-07 10:20〕** 下面的「做法」已完成：两处缺陷已修（5ea364dd），闸门已重跑。Heart 接缝判据按样本加权均值不过（1.70 → 1.82 mm），其余判据都过。数字在待决定页第 7 项与 `data/investigations/neckspike-step5-20261207/`，等用户上屏后决定。不要为了接缝去调旋钮（见 neckspike.md「不要做的事」）。

- **做法**：先确认 AU 修好了审查发现的两处缺陷，再用候选旋钮重跑 vscore/vcmp、rpop、wsweep 与侧压接缝。数字写进待决定页第 7 项，由用户决定是否默认开。
- **判据**：可见外凸帧与结针帧明显下降，峰值不升；Heart 侧压接缝不大于基线（约 1.7 mm）；rpop 不新增拒帧；手感不变。
- **已试过不行（不要再试）**：
  - 结口片整体刚性 `mcap`、`gasAreaMouthRigid`：对针有效，但侧压接缝不过；round、heart 变差。
  - 结口实体面积下限 `mfloor`：结针减 82 %，但生出 Rabbit-Cookie 新钩（12 px）和 Heart 小钩。
  - 可见转角上限：拖拽滞后 19.2 → 12.6–13.7 mm。
  - 弧长面积平均 `asarc`：拖拽滞后 19.2 → 20.1 mm，侧压接缝变差。
  - `areasmooth` 12、窗面并点留最小间距、颈目标随颈弯、喉道面积下限：都不胜默认。
  - 整环凹角裁剪：不可用。

### 11.5 按压力度与结口折叠（pressknot，长期）

- **背景**：用户已同意默认 30 N、范围 0–50 N。要提高按压力度，先得修好结口折叠。
- **推荐下一步**：给「按住时整球平移的保持场」加一个**沿颈部平滑衰减的通用权重**。按离结口的弧长 s 取权重 w = clamp(s / L, 0, 1)，L 取颈长（可由现有的 `referenceNeckResponseWeights` 一类数据得到）。结口和颈不再受这个场的拖拽，由球身拖着走；球身仍承担反作用。
- **判据**：
  - 七族在 30/100/270 N 下按压与拉扯，凹/凸深度与关时相差不超过约 5 %。
  - 270 N 时结口折叠为 0（AV 的 `summ.py` 输出）。
  - 手感不变，ident-g 关时全同。
- **已试过不行**：AV 的原型掩码（`hangingNozzleMask` 加局部颈边）。它覆盖了球身大半（Round 166 个顶点里 126 个），凹陷随之几乎消失。
- **注意**：按压一侧还有第二个原因没查清。权重做好后，若拉扯不折而按压仍折，按 AV 说明里的分段转储方法（结口顶点 161–165、第 123–130 帧）查，不要先调参。
- 〔2026-12-09 更新：Milestone 2 已修复抓取态 `applySurfaceForce` 自平衡、结口权重排除（`0.048..0.082 m` C1 smoothstep）与 `.cursorPull` 向内片区锁定，同时保留 30 N 默认与 0–50 N 范围；`prodPressIndentsAboutTwoCentimetres`（`14.429 mm`）与 `SurfaceForceTests.testPressIndentsAboutTwoCentimetres`（`22.966 mm`）已去掉 `withKnownIssue` 通过，45 N 加力 Round/Heart 按压与拉扯 `foldAway = 0.0 mm`；上屏目检待 Milestone 3。〕

### 11.6 大堆不全入睡（pilenap）

- **已知结论**：10 球里只有 4/6 入睡，是布局抽签加上假的深对，不是单一缺陷。
- **已试过不行**：
  - 摩擦模式 9：过侧压与手感，但单用不增加入睡。
  - `deepv 2`：增加入睡，但 gdonut 侧压变差。
- **建议**：先读 AX 的说明。没有明确新思路就不要继续，这一项对用户可见的影响小（入睡只是省电）。

### 11.7 Notes 专属的局部充盈 relax（与「同一算法」冲突）

- **已试过不行**：粗跨度降 relax、跨度步长限制。两者都把拖拽滞后从 19 mm 改到 9–12 mm。
- **建议**：没有用户新要求时不动。它不影响其他族，改它风险大于收益。

### 11.8 材料曲线界面缺口

- **④ 显示 ΔP**：曲线点表格里加一列只读的 ΔP = 压力 − 当前环境气压（标准大气压 101325 Pa，或 App 的环境气压设置）。**不改存储格式**（v1/v2 兼容）。需要上屏看。
- **⑥ 字段文本撤销**：只在提交时（`onSubmit` 或失焦）把旧值登记到表单自己的撤销栈（MaterialCurveEditorForm 里已有 `undoPointEdits` 的模式），不要逐键登记。
- **⑧ 关表单清撤销历史**：这是有意的设计，自动备份已兜底。不改。
- **⑤ 预览气压**：待用户决定，不做。
- 〔2026-12-09 更新：④ 显示 ΔP、环境气压按钮与 ⑥ 字段文本撤销已在 Milestone 1（`b316d2c5`..`884ba528`）执行；Milestone 2 已进一步接通自定义张力曲线实时物理评估与 UI 选用/应用于后续新增气球（`CustomMaterialCurvePhysicsTests` 4/4、`MaterialCurveGapTests` 14/14），尚待 Milestone 3 实机 SettingsSheet 核对。〕

### 11.9 用户答复待决定页之后

- **closingWallPinch 改默认 2**：
  1. 把 `PhysicsWorld.closingWallPinch` 默认值改为 2，同时更新其文档注释。
  2. 跑 feelknobs，判据为数字不变。
  3. 冻结新探针作为新基线，后续 ident-g 对它比。
  4. 跑 `--filter` 涉及退避的测试套件（`grep -ln closingWallPinch Tests -r`）。
  5. 在 confirmed-current.md 记用户原话。
- **recoveryRetreatEasesOutAfterPasses 改默认开**：同上。另外测试 `CollapsedFrameEndTests` 要跑。
- **首吹限速**：见第 7 节表格最后一行。
- **resetCountOnLaunch**：只改 App 设置的默认值。注意 SettingsStore 的迁移：已保存的旧值不要被覆盖，只有新安装用新默认。迁移写法参考 2026-12-06 按压力度 5 → 30 N（`SettingsStore.swift` 约 120 行）。
- 〔2026-12-09 更新：§11.8（曲线 UI 缺口）与 §11.9（Milestone 1 默认值与迁移）已于 Milestone 1（`b316d2c5`..`884ba528`）执行；§11.5（`applySurfaceForce` 2 cm 凹陷与 45 N 结口清洁，同时保持 30 N 默认）以及 R23 实时曲线、Dock 非 AX 兜底、Force Touch 校准持久化与 Sparkle 高光开关已于 Milestone 2 执行并验证；剩余 Milestone 3 为 SVG R24、Release `.app` 构建与上屏/FPS 检查、存储检查及向 `main` 整合。〕

## 12. 会话收尾（每次结束前）

1. 把完成的工作提交并推送，核对远端。
2. HANDOFF 写一条，内容包括：做了什么、结果数字、没做完的、下一步。
3. 自己启动的进程都停掉（App、闸门、构建）。
4. tmp 下的测试数据：留下有用的结论，大目录可删。删除前确认它不是唯一的恢复来源，见 AGENTS.md。
5. 需要时运行 `python3 scripts/dev/storage_check.py`，把结论写进 HANDOFF。
