# notes 出生点两段式 + 出生斜坡 + 出生自交兜底（交接段第十一节）

分支 `worktree-agent-aa0b1b1c3db90515e`，工作树
`~/Documents/Dev/BalloonSpace/.claude/worktrees/agent-aa0b1b1c3db90515e`。
基线是本工作树的 HEAD `ba19a18`（决策190、191、192 之后的 main），**不是**状态文件第十节那张表所在的
分支 `efc1216`——所以「改前」一列与第十节的数字不完全相同（第十节跑在 ContactSolver 三点分配那一版上，
那一版已被决策190 作废）。改前／改后两列都在本机、同一 HEAD、同一二进制口径下重跑。

**第三段的判据换过一次**（提交 `5c33263` → 本次）。第一版按几何判：「留白装不下就直接生到后方层」。
它把 `CoveredScreenTests.testOrdinaryWindowCoverageSquashesButDoesNotRetreat` 判红了——
覆盖 0.8 的居中窗口留白 122×79 mm 同样装不下 281 mm 的 round，20 只全部被送到后层，
而那条用例钉的正是需求方已验收的「普通窗口压得扁气球但不该把它退避走」（决策169）。
编排者 2026-09-18 定案改成**事后判定**：装不下的球照常生在普通层，只在出生后的前 K 帧里
查真自交，**压出自交了才**换到后方层。第 6 节留着第一版的全部数字，作为「为什么不能只看几何」的证据。

## 1. 改了什么

| # | 改动 | 位置 |
|---|---|---|
| 1 | 出生点两段式：先找整只放得进去的连续空白，找不到改按「重叠面积比 + 权重×装不下的长度比」打分，仍放不下就报 `fits == false` | `Sources/BalloonCore/PhysicsWorld.swift`：`leastOverlappingSpawn`、`freeSpans`、`spawnPosition`（返回值改成 `(center, fits)`） |
| 2 | `fits == false` 只挂一个观察窗口（`spawnFitWatchFramesRemaining = 10`），层级仍是普通层 | `PhysicsWorld.swift` 的 `spawn` |
| 3 | 每帧末 `applySpawnSelfIntersectionWatch`：观察窗口内查 `hasTrueSelfIntersection`，真自交才换 `.behind` 并记 `spawnedBehind`；换层同时按决策123 复位形状并挪回允许区域 | `PhysicsWorld.swift` 的 `applySpawnSelfIntersectionWatch`、`hasTrueSelfIntersection`、`keepInsideAllowedBounds` |
| 4 | 返回路径：所有普通层窗口与包围盒的重叠比降到 `crushReleaseMaxOverlap = 0.25` 以下就回普通层（决策187 口径） | `RetreatStateMachine.observeSpawnBehindRelease`、`PhysicsWorld.endFrame` |
| 5 | `BalloonInstance.bornAt`，`windowContactRamp` 起点取 `max(窗口首次出现, 气球出生)` | `PhysicsWorld.swift` 的 `windowContactRamp` |
| 6 | `step(..., maxSubsteps: Int? = nil)`，`n = max(1, min(n, maxSubsteps ?? PhysicsWorld.maxSubsteps))` | `PhysicsWorld.step` |
| 7 | 探针加 `--no-spawn-behind`／`--no-born-ramp` 两个 A/B 开关 | `scripts/dev/notes_spawn_main.swift` |

### 惩罚项权重的依据

打分是两个**无量纲**量相加：`重叠面积 ÷ 包围盒面积`（0 到 1）＋ `权重 × 惩罚长度 ÷ 包围盒对角线`，
惩罚长度 = `max(0, 气球高 − 竖向可用留白) + max(0, 气球宽 − 横向可用留白)`。

权重要大到「任何差一格留白的点都输给装得下的点」。网格是 `spawnFallbackGridSteps = 48` 档，
2.317×1.506 m 的屏幕上一格约 31 mm；notes 包围盒 366×307 mm、对角线约 478 mm，
于是一格的惩罚差约 31/478 = 0.065，而重叠比的最大差是 1 →
权重 ≥ 1/0.065 ≈ 15.4，取 **16**（`PhysicsWorld.spawnFitPenaltyWeight`）。
网格加密或屏幕尺寸大改时这个数要按同一条算式重算。

「可用留白」按候选包围盒算：只有**横向与包围盒有重叠**的窗口才挡得住竖向（反之亦然）。

### 观察窗口 K = 10 的依据

改前在 band:0.82 那一档量的七个形状里，首次真交错最晚的是 **bunny 的第 9 帧**
（notes／treble／rabbit-cookie 都在第 0 帧，round／heart／donut 从不），10 帧刚好盖住它。
加上出生斜坡之后交错还会再晚一点出现（0.82 档 notes 由第 0 帧推到第 2 帧），仍在窗口内。
再往后就不该算「出生挤压」了——那时窗口斜坡已满、气球也稳态，属于运行期问题，归退避判据管。

### 代价

真自交检测是 O(n²)：notes 96 顶点、环距 > 3 且排除气嘴区，**一帧约 4.3 千对线段求交**，
一只球最多做 10 帧（约 4.3 万对），而且**只在「出生时装不下」这一支**发生——
常规出生（找得到空位）一次都不做。换层或窗口走完即归零，每只球最多判一次。

### 换层同时复位形状（决策123 那条路）

只换层**不管用**：实测只换层不复位时，已经形成的 2 对交错在后方层里跑满 2 秒（120 帧）
一位不动（`SpawnFitTests` 当时红在这一条）。状态文件第十节真因 (c) 已经判过，
「线穿过环」的拓扑不是局部法向修正能拆的，出路是刚体拟合兜底一次性复位。
球这时出生不到 10 帧、没有任何用户交互落在它身上，复位在观感上等于「它本来就是这样生出来的」。

复位之后还要**挪回允许区域**：`resetShapeToGoal` 是围绕当前质心放回静息形状的，
而被压扁的球质心常常已经贴到边上——band:0.90 那一档复位后包围盒上沿越过天花板约 22 mm，
下一帧墙把那几个顶点推回来，单帧顶点速度冲到 2.6 m/s，第 3 帧就重新折出 2 对自交
（`--gravity 0` 对照同样如此，所以不是重力，就是这道墙）。加上这一步之后 0.90 档也干净了。

### 低覆盖逐位不变的机制

`leastOverlappingSpawn` 只在 `spawnPosition` 的随机 64 次与半格点阵两轮**都找不到空位**时才会被调用，
低覆盖场景压根走不到它。即使走到了，第一段的扫描顺序（先 y 后 x、严格小于取先到者）与老代码相同，
所以「存在零重叠点」那一支返回的点逐位相同。
实测：`CoveredScreenTests.testLowCoverageSpawnIsUnchanged`（覆盖 0.30）绿。

## 2. `notes_spawn_main` 改前／改后

```
python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_spawn_main.swift -o <out>/notes.swift
swiftc -O <out>/notes.swift -o <out>/notes
<out>/notes --scene band:0.82 --frames 600 --quiet
```

### 2.1 band 四档与 clear（形状 notes，600 帧）

| 场景 | 留白 mm | 首交错帧｜对数 | 尾段60帧交错 | 尾｜ω｜rad/s | 峰穿透 mm | 换层帧 |
|---|---|---|---|---|---|---|
| clear 改前 | — | 从不 ｜0 | 0.00 | 0.0137 | 0.0 | 不换 |
| clear **改后** | — | 从不 ｜0 | 0.00 | 0.0137 | 0.0 | 不换 |
| 0.63 改前 | 279 | **第0帧** ｜2 | 2.00 | 0.0009 | 3.4 | 不换 |
| 0.63 **改后** | 279 | 从不 ｜0 | **0.00** | 0.0353 | 1.6 | **不换**（斜坡够用） |
| 0.82 改前 | 135 | **第0帧** ｜5 | 4.00 | 0.0335 | 31.4 | 不换 |
| 0.82 **改后** | 135 | 从不 ｜0 | **0.00** | 0.0237 | 158.2 | **第2帧** |
| 0.90 改前 | 75 | **第0帧** ｜4 | 3.43 | 0.4085 | 55.6 | 不换 |
| 0.90 **改后** | 75 | 从不 ｜0 | **0.00** | **0.0001** | 219.7 | **第1帧** |
| 0.92 改前 | 60 | **第0帧** ｜2 | 2.00 | 0.6799 | 692.7 | 不换 |
| 0.92 **改后** | 60 | 从不 ｜0 | **0.00** | **0.0001** | 231.4 | 第1帧 |

「首交错帧」是探针按 notes 顶点分段算的口径；核心的判据是整条轮廓的真自交（环距 > 3、排除气嘴区），
比探针那条更早触发，所以 0.82 档核心在第 1 帧末就判到、第 2 帧已经在后方层，探针那条从来没记到过交错。

改后一列的「峰穿透」不是缺陷：它量的是顶点陷进**普通层窗口矩形**的深度，
而后方层根本不与窗口碰撞（`projectWindows` 里 `where w.layer == b.layer`），
球安静地待在窗口画面的下面，穿透数只是「它与窗口矩形在屏幕上重叠多少」。
clear 一列改后逐位相同。

**0.63 那一档根本没换层**：出生斜坡就把它救回来了（见 §2.6 的隔离 A/B），
它留在普通层被压扁、不自交，也就没有触发第三段。这正是新判据想要的行为。

### 2.2 「装不下」这个前置过滤的临界（实测夹出来的）

前置过滤用的是**出生那一刻、预热子步之前**的包围盒，比稳态的 360.8×308.1 mm 略小，
被两条实测夹住：band:0.62（留白 286.1 mm）不挂观察窗口，band:0.63（278.6 mm）挂。
即出生态包围盒高在 **279 到 286 mm 之间**，临界正好落在第十节量到的 0.62／0.63 之间。
band60 与 topband:0.8（留白 301.2 mm）装得下，连观察都不做。

### 2.3 更接近真实桌面的几个场景

| 场景 | 改前 首交错帧｜对数 | 改前 尾段交错 | 改后 首交错帧 | 改后 尾段交错 |
|---|---|---|---|---|
| tiles（两块并排铺满、中间一条 60 mm 的缝） | **第0帧 ｜24 对** | 0.00 | **从不 ｜0** | 0.00 |
| full（整屏一个窗口） | **第0帧 ｜38 对** | 2.00 | **从不 ｜0** | **0.00** |
| band95（上下只留 37 mm） | **第0帧 ｜11 对** | 2.00 | **从不 ｜0** | **0.00** |
| topband:0.8（留白 301 mm） | 从不 | 0.00 | 从不 | 0.00（留普通层） |
| band60（留白 301 mm） | 从不 | 0.00 | 从不 | 0.00（留普通层） |

### 2.4 撤走窗口后回普通层

`--scene band:0.82 --frames 240 --remove-window-at 120 --every 5`（`raw/v2/b082_remove.txt`）：
第 120 帧撤窗，**同一帧**层级就变回 `normal`，交错 0、穿透 0，其后 120 帧里质心每 5 帧只挪 2 mm。
没有决策169 那种「回普通层瞬移」的迹象（那条的门槛是单帧质心位移 120 mm）。

### 2.5 7 形状（band:0.82，600 帧）

判据是 notes 的顶点编号写死的，对别的形状只有「全轮廓自交」有意义，这里照第十节的口径一并列出。

| 形状 | 改前 首交错帧 | 改前 尾段交错 | 改后 首交错帧 | 改后 尾段交错 |
|---|---|---|---|---|
| round | 从不 | 0.00 | 从不 | 0.00 |
| heart | 从不 | 0.00 | 从不 | 0.00 |
| donut | 从不 | 0.00 | 从不 | 0.00 |
| rabbit-cookie | 第0帧 | 0.00 | 第2帧（1次，随即换层复位） | 0.00 |
| bunny | 第9帧 | 0.00 | 从不 | 0.00 |
| treble | 第0帧 | 2.00 | 从不 | 0.00 |
| notes | 第0帧 | 4.00 | 从不 | 0.00 |

### 2.6 三条改动各自的贡献（隔离 A/B，在第一版上量的）

`--no-spawn-behind` = 两段式打分与出生斜坡照做、但不走第三段；再加 `--no-born-ramp` = 只剩打分。

| 场景 | 只有打分 | 打分＋出生斜坡 | 三条齐（产品默认） |
|---|---|---|---|
| 0.63 | 第0帧 2对，尾段 2.00 | 从不，尾段 **0.00** | 从不，尾段 0.00 |
| 0.82 | 第0帧 5对，尾段 5.00 | 第2帧 2对，尾段 5.00 | 从不，尾段 **0.00** |
| 0.90 | —（未跑） | 第1帧 2对，尾段 **5.87**、｜ω｜0.2996 | 从不，尾段 **0.00** |
| 0.92 | —（未跑） | 第2帧 2对，尾段 **16.87**、｜ω｜3.2553 | 从不，尾段 **0.00** |

**要点（实测）**：两段式打分单独**不能**修好这条缺陷，在 0.90/0.92 两档甚至**比改前更差**
（0.92 尾段 2.00 → 16.87、｜ω｜0.68 → 3.26）——它把出生点从屏幕中段挪到贴边的留白里，
球被窗口边与屏幕墙对夹，比原来「整只埋在窗口中间」更容易被撕。
0.63 那一档修好它的是**出生斜坡**；0.82 及以上要靠**换层加复位**。三条缺一不可。

### 2.7 与 seed 无关

`band:0.82 --seed 1/3/7/12 --frames 300`，去掉打印 seed 的那一行之后四份输出 md5 相同
（第一版上量的：`1baa103c373dcd82e93433ce9d75f055`）。出生点走的是确定性网格扫描。

## 3. 参考试验 A 到 E 与按压守门

流程按 `data/tests/p1-reference-comparison.md`：`amalgamate.py --harness harness_main.swift` → `swiftc -O`
→ `./kernel_ref A B C D E --time` → 去掉 `elapsedSeconds` 后 `json.dumps(..., sort_keys=True)` 取 md5。

| 版本 | md5 | 判定 |
|---|---|---|
| 仓库基线 `data/tests/swift-reference-run-2026-09-17.json` | `bdcf5a12deee0385682f45ed7305dacd` | — |
| 改前（本工作树 HEAD） | `bdcf5a12deee0385682f45ed7305dacd` | 逐位相同 |
| **改后（事后判定版）** | **`bdcf5a12deee0385682f45ed7305dacd`** | **逐位相同**（与基线 JSON 逐字节相等） |

A 到 E 没有窗口、没有出生兜底，也不走子步上限（`maxSubsteps` 默认 nil），逐位不变是**实测**。
按压守门 `press_main --quasi --grab 5`（第一版上量的，本次未再动接触路径）：
indent **20.10 mm**、面积比 0.9962、max_lambda 5.957，与决策191 记录相同。

## 4. 测试

`swift test --disable-sandbox --scratch-path <worktree>/.build --jobs 3 --filter <套件>`

| 套件 | 执行 | 失败 | 秒 |
|---|---|---|---|
| SpawnFitTests（新增） | 6 | 0 | 6.0 |
| SubstepCapTests（新增） | 3 | 0 | 4.6 |
| RetreatCoverageTests | 5 | 0 | 22.6 |
| ContactTests | 4 | 0 | 0.3 |
| WorldTests（`--filter WorldTests` 含 LegacyPhysicsWorldTests） | 18 | 0 | 23.1 |
| SurfaceForceTests | 13 | 0 | 52.0 |
| FrameDisplacementCapTests | 6 | 0 | 237.7 |
| **CoveredScreenTests** | **9** | **0** | 938.8 |

共 **64 项 0 失败**，全部在代码冻结之后的同一跑里。第一版判红的
`testOrdinaryWindowCoverageSquashesButDoesNotRetreat` 现在是绿的：
round 在覆盖 0.8 下被压扁、不自交，留在普通层。

守门用例的改前红取自 `git archive HEAD` 解出来的干净树（`raw/guard-red.log`，
第一版的守门文件），关键行：
`XCTAssertEqual failed: ("5") is not equal to ("0") — 覆盖0.82的横带下出生，第0帧就有5对真交错（层级normal）`。

## 5. 新增用例钉住什么

`Tests/BalloonCoreTests/SpawnFitTests.swift`（6 项）：

1. notes 在 band:0.82 下被压出自交 → 观察窗口内换到后方层，且换层 2 秒后真交错为 0。
2. **反面**：round 在覆盖 0.8 的居中窗口下留白同样装不下，但只是被压扁、不自交 → **留在普通层**，
   而且确实有面积亏空。这条就是纯几何判据过不去的那一关。
3. 留白装得下的照旧生在普通层；换到后层的在窗口撤走后 30 帧内回普通层。
4. 用户显式 `setLayer` 摆过的球不被这条返回路径误归还。
5. `spawnBehindWhenNoRoom = false` 时退回决策164 行为。
6. 观察窗口会关：出生时装得下的球，之后再被窗口压上来也不走这条路。

`Tests/BalloonCoreTests/SubstepCapTests.swift`（3 项）：默认 nil 与显式传全局上限逐位相同、
压到 2 之后轨迹必须变、传 0 也要能跑完一帧。

## 6. 第一版（纯几何判据）的数字，留档

第一版是「留白装不下就直接出生到后方层」，提交 `5c33263`。它在探针上的成绩与现在这版接近
（0.63/0.82/0.92 尾段 0.00，0.90 残留 2 对来自落地冲击），但**判红了一条既有验收**：

```
CoveredScreenTests.swift:112: XCTAssertTrue failed
  - 覆盖0.8属于日常情形，不该有球退避（实测退避20只）
CoveredScreenTests.swift:117: XCTAssertGreaterThan failed: ("0.00107937") is not greater than ("0.05")
  - 覆盖0.8下应当看得出被压扁（实测最大亏空0.0010793749918051043）
```

**为什么几何判据分不开这两件事**（算出来的几何量）：

| 场景 | 留白 | 包围盒 | 装不下的比例 | 最优点的重叠比 | 要的行为 |
|---|---|---|---|---|---|
| notes，横带 0.63 | 279 mm | 307 mm | 9% | 0.09 | 出生到后层 |
| round，居中 0.8 | 122 mm | 281 mm | 56% | 0.56 | 留在普通层被压扁 |
| notes，横带 0.82 | 135 mm | 307 mm | 56% | 0.56 | 出生到后层 |

两个量的排序是反的：必须走后层的那一档反而压得最少。任何「装不下多少才算装不下」的门限
都同时满足不了两条。真正的区别是**形状扛不扛得住**，那要看结果——这就是改成事后判定的理由。
第一版的原始输出在 `raw/before`、`raw/after`、`raw/ab`、`raw/extra`、`raw/seeds` 里；
事后判定版在 `raw/v2`。
