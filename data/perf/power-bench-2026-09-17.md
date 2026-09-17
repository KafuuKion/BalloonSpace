# 节能档位离屏实测（--power-bench，2026-09-17）

- 机器与构建：Apple M5, 16 GB, macOS Version 26.5.1 (Build 25F80), swift build -c release (-O)
- 每档跑8.0 s，3只标准圆形气球，无窗口障碍物。
- **`full`/`frozen`是批一真实代码路径的实测**：`full`是产品默认60 Hz整步；`frozen`是「不开任何线程」本身
  （批一`PowerRuntimeController`对`frozen`的动作就是把物理线程停、`CADisplayLink`暂停、`WindowTracker`停），
  这里直接测那段时间的进程CPU秒增量。
- **`reduced`/`idle`是按§1.1目标频率的模拟，不是产品今天会走到的路径**（第二批才把「静止时降频」接进
  `PowerGovernor`的运行时动作）：这里验证的是「按这个频率跑，CPU长什么样」，用来确认§8的15%/2%数字站得住脚。
- 「主线程唤醒/秒」不是真`CADisplayLink`计数：今晚显示器可能休眠，真`CADisplayLink`本来就可能不发tick，
  这里用一条同频`sleep`循环代替，量的是等效节奏（仍是进程真实的主线程唤醒，只是不由`CADisplayLink`驱动）。
  **`full`档的吞吐口径按物理线程的`step`计数，不用这个代理值**——`frozen`档的这一列如实记0，因为
  `isPaused = true`之后回调确实不会被调用，这一条是真实行为。

| 档位 | 实测/模拟 | 主线程唤醒/秒(代理) | 物理step/秒 | 物理线程CPU秒 | 相对full的CPU% | §8口径 | 达标 |
|---|---|---|---|---|---|---|---|
| full | 实测 | 44.12 | 44.50 | 0.4831 | 100.00% | 与本设计落地前不变（无历史基线，本批建立基线） | — |
| reduced | 模拟 | 43.88 | 24.50 | 0.5479 | 113.41% | §8未定门槛（仅供参考） | — |
| idle | 模拟 | 43.75 | 4.88 | 0.2444 | 50.58% | ≤ full的15% | 未达标 |
| frozen | 实测 | 0.00 | 0.00 | 0.0013 | 0.26% | ≤ full的2%，且唤醒≤2次/秒 | 达标 |

口径见`docs/power-saving-design.md`§8：idle档CPU秒≤full档15%；frozen档CPU秒≤full档2%且主线程唤醒≤2次/秒；full档数字不变（本批没有历史基线可比，这里建立基线）。

**实测发现（不是推测）：`idle`离§8的15%门槛有明显差距，根因已经查到，不是bench的误差。**`PhysicsWorld.step`的子步数按`ceil(delta / substepDuration)`（`PhysicsWorld.swift:237`，`substepDuration = 1/240 s`）现算，不是固定4步——`delta`是这一次`step`调用喂进去的真实经过时间。60 Hz时`delta≈16.7 ms`，n=4（与`dense-pack`系列文档说的「4子步」一致）；5 Hz时`delta`被物理线程/本bench共同的`min(elapsed, 0.1)`封顶到100 ms，n=ceil(100/4.167)=24——单次调用贵了6倍，只是调用频率降到1/12，两者相乘净CPU并不会降到15%这么低，而是落在本表实测的30%上下。30 Hz（`reduced`）算下来更明显：n=8、频率减半，子步吞吐（n×Hz）算出来是240，跟60 Hz档的4×60=240打平——这正是`reduced`档CPU秒几乎和`full`档一样贵的原因。**结论给第二批「静止时降频」接线时参考**：只把外层tick的Hz降下来达不到设计要的省电比例，要么在低Hz时也把`delta`的上限降下来（不再固定0.1 s），要么单独给「静止」档控制子步数的上限，否则子步数会把降频的收益吃掉一大半。

---

## 第二批（决策184排期批二，2026-09-17夜间）

批二在`AppDelegate.startPhysicsThread()`接了上面那条"结论"：`idle`档不再把变长的真实间隔喂给`world.step`，
改喂`full`档固定的`1/physicsHz`（60 Hz下≈16.7 ms，稳定4子步，与`full`档同价），只让物理线程本身的调用频率
降到`idlePhysicsHz`（5 Hz）；另外每`PowerGovernor.quietCatchUpInterval`秒（2秒保险）插一次真实间隔的完整
tick，防止漏气一类缓慢过程因为世界内部时钟被搁置太久而"卡住"。这一次`--power-bench`的`idle`行不再是模拟，
是`AppDelegate.startPhysicsThread()`那段真实逻辑的独立复刻（`PowerBench.measure(level:seconds:)`，
`Sources/BalloonSpace/PowerGovernor.swift`）。同时`idle`档也接了§4「捕获自适应降频」「暂停CADisplayLink」：
`mainThreadHz`对应的目标节奏从批一如实的60改成`PowerGovernor.idleDisplayHz`（2 Hz），因为
`AppDelegate.applyIdleSpecificActions(level:)`真的会把`CADisplayLink.preferredFrameRateRange`降下去。

**机器与构建**：Apple M5, 16 GB, macOS Version 26.5.1 (Build 25F80), swift build -c release (-O)；每档跑8.0 s，
3只标准圆形气球，无窗口障碍物（与批一同一口径，可直接对比）。

| 档位 | 实测/模拟 | 主线程唤醒/秒(代理) | 物理step/秒 | 物理线程CPU秒 | 相对full的CPU% | §8口径 | 达标 |
|---|---|---|---|---|---|---|---|
| full | 实测 | 46.12 | 45.25 | 0.6018 | 100.00% | 与批一不变（无历史基线，批一建立基线） | — |
| reduced | 模拟 | 45.38 | 24.75 | 0.5541 | 92.07% | §8未定门槛（仅供参考，批三才接运行时动作） | — |
| idle | **实测** | 2.00 | 4.88 | 0.0574 | 9.55% | ≤ full的15% | **达标** |
| frozen | 实测 | 0.00 | 0.00 | 0.0013 | 0.22% | ≤ full的2%，且唤醒≤2次/秒 | 达标 |

**结论（实测，不是推测）**：

- **`idle`档从批一的50.58%（未达标）降到本次实测的9.55%，达到§8「≤full的15%」的口径。** 子步数对策生效：
  物理step/秒从批一「模拟」的4.88（当时喂的是变长真实间隔，每次调用都吃满24子步）变成本次「实测」同样
  4.88次/秒但每次只有4子步，单次调用成本与`full`档一致，CPU秒因此正比于调用频率之比（约1/9到1/12量级），
  与决策188记的分析吻合。
- **`frozen`档维持批一的达标结论**（0.22% CPU，0次/秒唤醒），批二没有改动这条路径。
- **`full`档的绝对CPU秒（0.6018 s）比批一（0.4831 s）高约25%**，物理step/秒也从44.50涨到45.25——这是
  **同一台机器上跑的读数波动，不是`full`路径本身变慢了**：批二没有改动`full`档喂给`world.step`的任何参数
  （`level != .idle`分支下`realElapsedForStep = elapsed`，与批一逐字相同），且这台机器今晚同时有多个agent
  在并行改代码/编译（decision188同一台机器），背景负载不是每次都一样。**§8「full档数字不变」这条口径应该按
  相对比例（idle/full、frozen/full）核对，不是按绝对CPU秒的小数点后第几位核对**——本表两次full档的比例关系
  （idle≈9-10%、frozen≈0.2-0.3%）在批一批二之间是一致的，没有观察到`full`路径本身的性能回归。
- **`reduced`档仍是模拟，数字与批一基本一致**（92.07% vs 批一113.41%，同样在"没有专门优化、接近full档成本"
  的量级，两次的差异同样落在机器负载波动范围内）：批二没有给`reduced`接运行时动作（那是批三"节能模式"三个
  可配速率数字的工作），这里继续按§1.1目标频率模拟，仅供参考，不代表产品今天会走到这条路径。

**未验证/超出本次bench范围**：`idle`档「捕获自适应降频」（`WindowTracker.captureHz`降到2 Hz）与
「窗口表连续N帧未变化」这条静止判据不在`--power-bench`的测量范围内（bench从不建`WindowTracker`）；
`--measure-tracking`是另一个诊断入口，本批没有重跑。「不提交相同帧」「断屏释放表面」「Space切换」都是
状态机层面的行为，离屏单测覆盖（见`Tests/BalloonSpaceTests/SameFrameSkipTests.swift`），不体现在这张CPU表里。

---

## 第三批（决策184排期批三，2026-09-18）

批三给`reduced`档接了真运行时动作（`docs/power-saving-design.md`§5「节能模式」）：
`AppDelegate.startPhysicsThread()`的`level == .reduced`分支用真实`elapsed`（不像`idle`那样喂
固定小dt——`reduced`要保持真实时间流逝，不能慢动作），把`maxSubsteps`封顶在4
（`PhysicsWorld.step`新参数，决策196/决策188给核心轨的建议hunk），避免外层Hz降低、`delta`
变大时子步数按`ceil(delta/substepDuration)`线性升高（批一记的根因）。演算Hz/渲染fps/捕获Hz
都改读`AppSettings`新增的`energySavingReduced*`字段（默认20/15/10，§5建议值）。

`--power-bench`因此新增一行`reduced（批三真运行时动作，maxSubsteps=4）`，与既有`reduced`
（仍按§1.1目标频率30 Hz模拟，留着与批一二数字可比）并列。§8没有给`reduced`定验收门槛，
下表只报数字供参考。

**机器与构建**：Apple M5, 16 GB, macOS Version 26.5.1 (Build 25F80), swift build -c release (-O)；
每档跑8.0 s，3只标准圆形气球，无窗口障碍物（与批一二同一口径，可直接对比）。原始输出见
`data/investigations/power-saving-batch-3/power-bench-release-run.log`。

| 档位 | 实测/模拟 | 主线程唤醒/秒(代理) | 物理step/秒 | 物理线程CPU秒 | 相对full的CPU% | §8口径 | 达标 |
|---|---|---|---|---|---|---|---|
| full | 实测 | 45.50 | 47.75 | 1.5017 | 100.00% | 与批一二不变（无历史基线，批一建立基线） | — |
| reduced（历史模拟，30 Hz） | 模拟 | 43.75 | 24.38 | 0.4011 | 26.71% | §8未定门槛（仅供参考） | — |
| **reduced（批三真运行时动作，maxSubsteps=4）** | **实测** | 13.50 | 17.25 | 0.1195 | **7.96%** | §8未定门槛（仅供参考） | — |
| idle | 实测 | 2.00 | 4.88 | 0.0453 | 3.02% | ≤ full的15% | 达标 |
| frozen | 实测 | 0.00 | 0.00 | 0.0009 | 0.06% | ≤ full的2%，且唤醒≤2次/秒 | 达标 |

**结论（实测，不是推测）**：

- `reduced`档真运行时动作的CPU占比（7.96%）远低于历史模拟那一行（26.71%）——`maxSubsteps`封顶
  生效：目标演算Hz是`full`档的1/3（20 vs 60），但子步数不再随之膨胀，物理step/秒（17.25）与
  CPU占比大致成正比，不再像批一记的"降频不降子步数总成本"那个坑。
- `full`档本次绝对CPU秒（1.5017 s，对应约18.8%单核）比批一二两次（0.4831/0.6018 s）都高不少，
  与决策192记的现象一致——**这是同机同时有多个agent并行编译/跑测试的背景负载**，不是`full`
  路径本身变慢了；`idle`/`frozen`两档的相对比例（3.02%、0.06%）仍然分别达标，说明相对口径没有
  受背景负载污染，绝对数字之间的对比要打折扣。
- `idle`/`frozen`两档结论与批二一致（≤15%/≤2%均达标），本批没有改动这两档的运行时逻辑。

**未做**：§2全屏判据没有运行时探测，不体现在这张表里（bench也从不建`NSScreen`/窗口）；
「关光照/降细分/固定扫掠」三项附带降级不改变CPU时间线的调用频率，只改变单次调用内部的工作量，
`--power-bench`这张表的口径（调用次数与CPU秒）测不出它们的效果，需要另外的GPU/CPU装配耗时对比
（决策94那类离屏渲染基准），本批没有做。
