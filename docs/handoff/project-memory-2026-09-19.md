# 项目记忆导出（2026-09-19，编排者会话的持久记忆，供其他 agent 阅读）

这些是编排 agent 在 2026-09-17 到 19 三天里从需求方的纠正与实际踩坑中积累的工作规则，原本存在会话外的记忆目录，其他 agent 读不到，故一次性导出到此。每条含事实、为什么、怎么用。与 `docs/development-guide.md` §2 到 §3、§8 的正式规范互补，冲突时以指引为准，但这里的每条都是实际发生过的事。

## orchestration-rules-overnight（memory）

摘要：需求方对无人值守长跑的编排规则：什么自己做、什么派出去、每次派工必须显式给 model、回报体积控制

需求方（BalloonSpace 项目）在无人值守的长跑里要求编排者只做「一次成型、不需要编译或测试循环」的事（文档、决策记录、版本号、commit），凡是要跑 swift build/test、要根因调查、要先探索才知道改哪的活一律派 agent。每次派工必须显式给 model：opus 给物理内核与根因，sonnet 给应用层、机械改动、测试、探针、文档，haiku 给纯机械批量替换；不要用 subagent_type fork。每个 agent 用独立 `--scratch-path`，派出前先划文件归属写进 prompt。agent 的原始日志写进 `data/investigations/<主题>/README.md`，回报只留真因、关键数字表、改了什么、跑了几个用例、从哪接、实测与推测的区分。

**Why:** 编排者主循环的额度是最稀缺的资源；上一轮有 agent 报「全量退出码 0」实际只跑了 1 个不相关用例，所以核对用例数与 A/B 数字不准省。

2026-09-18 夜补充：需求方明示**派工不要排队**，「无需排队，除非有冲突可能性」；机器负载（16 GB 上六七个 agent 同时编译）不是排队理由，「效率优先」。只有两条轨要改同一文件的同一区域才等；同一文件不同区域用 worktree 加合并 agent 照常并行。

**How to apply:** 判据只有一条：这件事会不会让我反复读编译器输出？会，就派出去。核对 agent 说法时看执行了几个用例、是哪几个；说「已修」要看 A/B 数字。只 commit 绝不 push。相关：[[lockscreen-test-scope]]

## lockscreen-test-scope（memory）

摘要：需求方锁屏离席、显示器休眠时哪些测试能做、哪些不能做，以及绝对不要调用 Chrome

需求方夜间锁屏离席、显示器休眠时：离屏渲染（渲染到 MTLTexture 再 getBytes）不受影响，`--render-preview`、`--overlay-preview`、`--material-preview`、`--pattern-stability`、`--overlay-stability`、`--lighting-preview` 照常跑。做不了的：截屏（锁屏态拿到黑图或失败）、`nextDrawable()` 与任何需要可见窗口的路径（含 `--settings-preview`）、EDR 的显示侧验证。读 NSScreen/CGDisplay 的测试可能读到 0 块屏，多屏相关测试一律用构造的 DisplayRegion 离屏跑。诊断模式激活策略必须 `.prohibited`（决策106）。**绝对不要调用 Chrome 浏览器工具**：锁屏下调用会卡死整个会话，需求方为此损失过一整晚。

**Why:** 把锁屏下的失败当成产品缺陷会误导调查；Chrome 卡死是实际踩过的坑。

**How to apply:** 遇到需要可见窗口的验证，记为「待需求方解锁后复测」而不是尝试开窗口。出包给需求方前必须重跑 `scripts/build_app.sh release`（swift build 不更新 bundle）。相关：[[orchestration-rules-overnight]]

## commit-with-explicit-paths（memory）

摘要：并行 agent 在工作树上 git checkout 会把文件留在索引里，编排者提交时必须用显式路径否则会误带进去

2026-09-17 夜间的实际教训：agent 用 `git checkout <rev> -- <files>` 把分支文件拿进工作树时，这些文件会**留在索引里（staged）**。编排者随后 `git add 自己的文件 && git commit` 会把整个索引一起提交，于是「另一提交再合」的退避半被提前带进了一条文档提交（`e56ef29`），提交信息与内容不符。

**Why:** 多个 agent 共用一个工作树，索引状态不受编排者控制；`git commit` 默认提交整个索引。

**How to apply:** 编排者提交一律写成 `git commit -F msg -- <显式路径列表>`（`git commit <pathspec>` 只提交这些路径的工作树内容，忽略索引里别的东西），提交前先 `git status --short` 看有没有 `A`/`M` 在第一列的、不属于本次的文件。给 agent 的 prompt 里禁止 `git checkout <rev> -- file`，改用 `git show <rev>:file > file`，就不会碰索引。相关：[[orchestration-rules-overnight]]

## parallel-tracks-via-worktree（memory）

摘要：多条轨要碰同一批文件时，用 Agent 的 isolation worktree 让它在分支上提交、再派一个合并 agent，比串行等文件归属快且冲突很少

2026-09-17 到 18 夜间在 BalloonSpace 上验证过的做法：当两条轨都要改 `AppSettings.swift`／`SettingsTabs.swift`／`AppDelegate.swift`／`PhysicsWorld.swift` 这类热点文件时，让其中一条用 `isolation: "worktree"` 在独立 worktree 里做并只在它自己的分支上 `git commit`（不 push、不切 main），完工后再派一个 sonnet 合并 agent 用 `git merge --no-commit --no-ff <分支>` 合进主工作树、解冲突、跑套件与参考对照，把文件 `git add` 进索引，由编排者提交。三次合并（notes 出生点、IF-5、节能第三批）里两次零冲突、一次两处小冲突，都一次通过。

**Why:** 串行等文件归属会让 CPU 空转几十分钟；两个 agent 直接改同一个工作树里的同一文件会互相覆盖。

**How to apply:** 主工作树只留一条轨改热点文件，其余用 worktree；worktree 分支名形如 `worktree-agent-<id>`，合并后保留留档。合并期间（`.git/MERGE_HEAD` 存在）编排者不能做部分提交，所以别的轨的文件要等合并提交后再用显式路径提交。相关：[[commit-with-explicit-paths]]、[[orchestration-rules-overnight]]

## post-release-handoff-protocol（feedback）

摘要：需求方要求每次出 release 包之后的交接顺序：同步项目文件、对话里报改动与测试项与待办及各自额度、把开发方案写进项目文件夹

2026-09-19 凌晨需求方定的流程：一版 release 出包之后，先把项目文件夹里的信息同步好（PROJECT_STATUS、指引决策、IF 登记、最终数字），然后在对话里报告四件事：改了什么、要测试什么、项目里还有多少待做事项、每个事项大约耗多少额度；最后把建议的开发方案与思路写进项目文件夹（不是只留在对话里）。

**Why:** 周额度剩余不多，需求方要按额度把大任务转交给别的 agent，所以每个待办都要带额度估算，方案要落在文件里让别的 agent 能接。

2026-09-19 需求方追加授权：出 release 包时可以直接终止他正在跑的 BalloonSpace 实例（`scripts/build_app.sh release` 会先用 `balloonctl quit` 请它退出），不需要提前问。

**How to apply:** 额度不足时只记录决策不实施，等需求方回来叫开工再动；5 小时窗口快用完时不要派新工、不要改既定目标，让在跑的 agent 跑完汇报。相关：[[orchestration-rules-overnight]]
